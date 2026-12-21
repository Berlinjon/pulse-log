import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase

@Suite("HealthMetricsRepository & UserProfileRepository Tests")
struct HealthMetricsAndProfileRepositoryTests {
    @Test("HealthKit sleep and weight upsert deduplicates while manual entries coexist")
    func testHealthKitSleepAndWeightUpsertDeduplication() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = HealthMetricsRepository(db: db)

        try repo.upsertSleepLog(SleepLog(
            id: "sl-1", dateKey: "2026-12-21", startAt: 100, endAt: 200,
            totalMinutes: 420, deepMinutes: 90, remMinutes: 100, coreMinutes: 230,
            source: "healthkit", externalId: "sleep-2026-12-21",
            createdAt: 1_000, updatedAt: 1_000
        ))
        try repo.upsertSleepLog(SleepLog(
            id: "sl-2", dateKey: "2026-12-21", startAt: 100, endAt: 245,
            totalMinutes: 465, deepMinutes: 110, remMinutes: 105, coreMinutes: 250,
            source: "healthkit", externalId: "sleep-2026-12-21",
            createdAt: 2_000, updatedAt: 2_000
        ))

        let sleeps = try repo.fetchSleepLogs(fromDateKey: "2026-12-20", toDateKey: "2026-12-22")
        #expect(sleeps.count == 1)
        #expect(sleeps[0].totalMinutes == 465)

        // Multiple manual weight entries on same day (externalId == nil) both persist
        _ = try repo.logManualBodyMetric(BodyMetric(
            id: "w-m1", dateKey: "2026-12-21", metricType: .weightKg, value: 75.2,
            unit: "kg", source: "manual", externalId: nil, createdAt: 1_000, updatedAt: 1_000
        ))
        _ = try repo.logManualBodyMetric(BodyMetric(
            id: "w-m2", dateKey: "2026-12-21", metricType: .weightKg, value: 74.9,
            unit: "kg", source: "manual", externalId: nil, createdAt: 2_000, updatedAt: 2_000
        ))
        // HealthKit weight upsert deduplicates
        try repo.upsertExternalBodyMetric(BodyMetric(
            id: "w-hk1", dateKey: "2026-12-21", metricType: .weightKg, value: 75.0,
            unit: "kg", source: "healthkit", externalId: "hk-w-1", createdAt: 3_000, updatedAt: 3_000
        ))
        try repo.upsertExternalBodyMetric(BodyMetric(
            id: "w-hk2", dateKey: "2026-12-21", metricType: .weightKg, value: 74.8,
            unit: "kg", source: "healthkit", externalId: "hk-w-1", createdAt: 4_000, updatedAt: 4_000
        ))

        let rowCount: Int = try db.read { conn in
            try conn.queryScalarInt("SELECT COUNT(*) FROM body_metrics WHERE deleted_at IS NULL;") ?? 0
        }
        #expect(rowCount == 3)
    }

    @Test("External activities remain strictly isolated from workout_sessions")
    func testExternalActivityRemainsIsolatedFromWorkoutSessions() throws {
        let db = try AppDatabase.makeInMemory()
        let healthRepo = HealthMetricsRepository(db: db)
        let workoutRepo = WorkoutRepository(db: db)

        try healthRepo.upsertExternalActivity(ExternalActivity(
            id: "act-1", dateKey: "2026-12-21", activityType: "running",
            durationSec: 1800, activeKcal: 320, distanceM: 5000,
            source: "healthkit", externalId: "hk-run-1",
            startedAt: 10_000, createdAt: 10_000, updatedAt: 10_000
        ))

        let acts = try healthRepo.fetchExternalActivities(dateKey: "2026-12-21")
        #expect(acts.count == 1)
        #expect(acts[0].activeKcal == 320)

        let sessions = try workoutRepo.fetchSessions(fromMs: 0, toMs: 1_000_000)
        #expect(sessions.isEmpty)
    }

    @Test("Weight trend computes 7-day moving average and UserProfile returns spec defaults")
    func testWeightTrendAndDefaultProfile() throws {
        let db = try AppDatabase.makeInMemory()
        let healthRepo = HealthMetricsRepository(db: db)
        let profileRepo = UserProfileRepository(db: db)

        let profile = try profileRepo.fetchOrCreateDefault()
        #expect(profile.dailyKcalTarget == 2000)
        #expect(profile.dailyWaterMlTarget == 2000)
        #expect(profile.dailySleepMinTarget == 450)
        #expect(profile.unitSystem == "metric")

        let weights: [(String, Double)] = [
            ("2026-12-15", 76.0),
            ("2026-12-16", 75.8),
            ("2026-12-17", 75.6),
            ("2026-12-18", 75.4),
            ("2026-12-19", 75.2),
            ("2026-12-20", 75.0),
            ("2026-12-21", 74.8),
        ]
        for (idx, (day, val)) in weights.enumerated() {
            _ = try healthRepo.logManualBodyMetric(BodyMetric(
                id: "wt-\(idx)", dateKey: day, metricType: .weightKg, value: val,
                unit: "kg", source: "manual", externalId: nil,
                createdAt: Int64(idx + 1) * 1_000, updatedAt: Int64(idx + 1) * 1_000
            ))
        }

        let trend = try healthRepo.fetchWeightTrend(fromDateKey: "2026-12-15", toDateKey: "2026-12-21")
        #expect(trend.count == 7)
        #expect(abs(trend.last!.movingAverage7dKg - 75.4) < 0.001)
    }

    @Test("Weight trend uses true 7-calendar-day window with prior lookback across gaps")
    func testWeightTrendSevenCalendarDayWindowWithLookback() throws {
        let db = try AppDatabase.makeInMemory()
        let healthRepo = HealthMetricsRepository(db: db)

        // Entry 20 days earlier must NOT be averaged into 2026-12-21's 7-day average,
        // while 2026-12-16 (5 days earlier, outside query start 2026-12-18) MUST be included via lookback.
        let samples: [(String, Double)] = [
            ("2026-12-01", 90.0), // 20 days ago: outside 7-day window
            ("2026-12-16", 74.0), // inside lookback for 12-18..12-21
            ("2026-12-18", 76.0),
            ("2026-12-21", 75.0),
        ]
        for (idx, (day, val)) in samples.enumerated() {
            _ = try healthRepo.logManualBodyMetric(BodyMetric(
                id: "gap-\(idx)", dateKey: day, metricType: .weightKg, value: val,
                unit: "kg", source: "manual", externalId: nil,
                createdAt: Int64(idx + 1) * 1_000, updatedAt: Int64(idx + 1) * 1_000
            ))
        }

        let trend = try healthRepo.fetchWeightTrend(fromDateKey: "2026-12-18", toDateKey: "2026-12-21")
        #expect(trend.map(\.dateKey) == ["2026-12-18", "2026-12-21"])
        // For 12-18: window [12-12..12-18] contains 12-16 (74.0) & 12-18 (76.0) -> avg 75.0 (NOT 80.0 with 12-01!)
        #expect(abs(trend[0].movingAverage7dKg - 75.0) < 0.001)
        // For 12-21: window [12-15..12-21] contains 12-16 (74), 12-18 (76), 12-21 (75) -> avg 75.0
        #expect(abs(trend[1].movingAverage7dKg - 75.0) < 0.001)
    }

    @Test("fetchOrCreateDefault is atomic and never overwrites a customized profile")
    func testFetchOrCreateDefaultPreservesCustomizedProfile() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = UserProfileRepository(db: db)

        var custom = UserProfile.defaultProfile(nowMs: 1_000)
        custom.dailyKcalTarget = 2450
        custom.onboardingDismissed = true
        try repo.update(custom)

        let fetched = try repo.fetchOrCreateDefault()
        #expect(fetched.dailyKcalTarget == 2450)
        #expect(fetched.onboardingDismissed == true)
    }
}
