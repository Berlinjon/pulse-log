import Testing
import Foundation
import CoreDomain
import LocalDatabase
import HealthBridge

@Suite("CoreMotion & Shortcuts Free-Account Sync Tests")
struct FreeAccountSyncEnginesTests {
    @Test("MotionActivityAggregator merges brief gaps, ignores low confidence and micro-walks, and preserves running/cycling")
    func testMotionActivitySegmentation() {
        let base = Date(timeIntervalSince1970: 1_760_000_000) // arbitrary fixed timestamp
        let events: [RawMotionActivityEvent] = [
            // Micro walk (90s) -> filtered out
            RawMotionActivityEvent(startDate: base, kind: .walking, confidence: .high),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(90), kind: .stationary, confidence: .high),
            // Running 10m + 60s traffic light pause + 8m running -> merged into 19m running segment
            RawMotionActivityEvent(startDate: base.addingTimeInterval(600), kind: .running, confidence: .high),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(1200), kind: .stationary, confidence: .medium),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(1260), kind: .running, confidence: .medium),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(1740), kind: .stationary, confidence: .high),
            // Low-confidence cycling (10m) -> ignored
            RawMotionActivityEvent(startDate: base.addingTimeInterval(2000), kind: .cycling, confidence: .low),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(2600), kind: .stationary, confidence: .high),
            // Valid high-confidence cycling (20m)
            RawMotionActivityEvent(startDate: base.addingTimeInterval(3000), kind: .cycling, confidence: .high),
            RawMotionActivityEvent(startDate: base.addingTimeInterval(4200), kind: .stationary, confidence: .high),
        ]

        let segments = MotionActivityAggregator.extractSegments(
            from: events,
            windowEnd: base.addingTimeInterval(5000)
        )

        #expect(segments.count == 2)
        #expect(segments[0].kind == .running)
        #expect(segments[0].durationSec == 1140) // 1740 - 600
        #expect(segments[1].kind == .cycling)
        #expect(segments[1].durationSec == 1200) // 4200 - 3000

        let ext = MotionActivityAggregator.makeExternalActivity(from: segments[0], distanceM: 3250)
        #expect(ext.activityType == "慢跑")
        #expect(ext.source == "coremotion")
        #expect(ext.distanceM == 3250)
        #expect(ext.externalId?.hasPrefix("cm-running-") == true)
    }

    @Test("ShortcutsSyncParser parses query URL with sleep, swimming workout, and weight idempotently")
    func testShortcutsQueryURLAndIdempotentUpsert() throws {
        let url = try #require(URL(
            string: "pulselog://sync?date=2026-12-22&sleep_min=465&deep_min=95&rem_min=110&weight_kg=70.8&workout=swimming&duration_min=45&distance_m=1500&kcal=390"
        ))
        let batch = try ShortcutsSyncParser.parse(url: url)

        #expect(batch.sleepLogs.count == 1)
        #expect(batch.sleepLogs[0].dateKey == "2026-12-22")
        #expect(batch.sleepLogs[0].totalMinutes == 465)
        #expect(batch.sleepLogs[0].deepMinutes == 95)
        #expect(batch.sleepLogs[0].source == "shortcuts")

        #expect(batch.bodyMetrics.count == 1)
        #expect(batch.bodyMetrics[0].value == 70.8)

        #expect(batch.externalActivities.count == 1)
        #expect(batch.externalActivities[0].activityType == "游泳")
        #expect(batch.externalActivities[0].durationSec == 2700)
        #expect(batch.externalActivities[0].distanceM == 1500)
        #expect(batch.externalActivities[0].activeKcal == 390)

        let db = try AppDatabase.makeInMemory()
        let repo = HealthMetricsRepository(db: db)

        // Apply twice — deterministic externalId must upsert without creating duplicates
        let r1 = try ShortcutsSyncParser.apply(batch, to: repo)
        let r2 = try ShortcutsSyncParser.apply(batch, to: repo)
        #expect(r1.totalImported == 3)
        #expect(r2.totalImported == 3)

        let sleeps = try repo.fetchSleepLogs(fromDateKey: "2026-12-22", toDateKey: "2026-12-22")
        let acts = try repo.fetchExternalActivities(dateKey: "2026-12-22")
        #expect(sleeps.count == 1)
        #expect(acts.count == 1)
    }

    @Test("ShortcutsSyncParser parses multi-workout JSON payload (swimming + jogging + sleep)")
    func testShortcutsJSONBatchPayload() throws {
        let json = """
        {
          "date": "2026-12-22",
          "sleep": { "totalHours": 7.5, "deepMinutes": 90, "remMinutes": 100 },
          "weightKg": 71.2,
          "workouts": [
            { "type": "游泳", "durationMin": 40, "distanceM": 1200, "activeKcal": 340, "startedAt": "2026-12-22T07:15:00+08:00" },
            { "type": "Running", "durationMin": 30, "distanceKm": 5.2, "activeKcal": 320, "startedAt": "2026-12-22T18:30:00+08:00" }
          ]
        }
        """
        let batch = try ShortcutsSyncParser.parseText(json)
        #expect(batch.sleepLogs.first?.totalMinutes == 450)
        #expect(batch.bodyMetrics.first?.value == 71.2)
        #expect(batch.externalActivities.count == 2)
        #expect(batch.externalActivities[0].activityType == "游泳")
        #expect(batch.externalActivities[1].activityType == "慢跑")
        #expect(batch.externalActivities[1].distanceM == 5200)
    }
}
