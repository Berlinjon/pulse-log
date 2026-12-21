import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase
@testable import MoveKitCatalog

@Suite("End-to-End Day Flow Integration Tests")
struct EndToEndDayFlowTests {
    @Test("Full day health flow across MoveKit 697, workout, nutrition, water, HealthKit metrics, heatmap, and backup/restore")
    func testFullDayHealthFlowEndToEnd() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-e2e-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let livePath = tmpDir.appendingPathComponent("pulselog.sqlite").path
        let backupURL = tmpDir.appendingPathComponent("pulselog-backup.sqlite")

        // 1. Open disk DB + seed 697 MoveKit exercises + 3 starter templates + 167 foods + load 16-muscle geometry
        let db = try AppDatabase.open(atPath: livePath)
        let exerciseCount = try MoveKitCatalogLoader().seedIfNeeded(into: db)
        #expect(exerciseCount == 697)
        try StarterTemplatesSeeder().seedStarterTemplatesIfNeeded(into: db)
        let foodCount = try FoodCatalogSeeder().seedIfNeeded(into: db)
        #expect(foodCount >= 160)
        let muscleMap = try MuscleMapGeometry.loadBundled()
        #expect(muscleMap.coveredMuscles.count == 16)

        // 2. Onboarding TDEE calculation & UserProfile update
        let profileRepo = UserProfileRepository(db: db)
        var profile = try profileRepo.fetchOrCreateDefault()
        let targets = NutritionCalculator.recommendedTargets(
            sex: .male, age: 28, heightCm: 178, weightKg: 76, activity: .moderate, goal: .cut
        )
        profile.biologicalSex = .male
        profile.birthYear = 1998
        profile.heightCm = 178
        profile.activityLevel = .moderate
        profile.goalType = .cut
        profile.dailyKcalTarget = targets.dailyKcal
        profile.proteinTargetG = targets.proteinG
        profile.carbsTargetG = targets.carbsG
        profile.fatTargetG = targets.fatG
        profile.onboardingDismissed = true
        profile.updatedAt = 10_000
        try profileRepo.update(profile)

        // 3. Start "推拉腿" workout session, log warmup + working sets, complete, and compute 7-day heatmap
        let workoutRepo = WorkoutRepository(db: db)
        let templates = try workoutRepo.fetchTemplates()
        let ppl = try #require(templates.first { $0.0.name == "推拉腿" })
        let session = try workoutRepo.startSession(title: "推拉腿 Day 1", templateId: ppl.0.id, startedAt: 20_000)

        let firstExerciseId = ppl.1[0].exerciseId // barbell-incline-bench-press (Chest)
        _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
            id: "e2e-w", sessionId: session.id, exerciseId: firstExerciseId,
            orderIndex: 0, setNumber: 1, setType: .warmup, weightKg: 40, reps: 12,
            isCompleted: true, createdAt: 21_000, updatedAt: 21_000
        ))
        for n in 1...3 {
            _ = try workoutRepo.addOrUpdateSet(WorkoutSet(
                id: "e2e-\(n)", sessionId: session.id, exerciseId: firstExerciseId,
                orderIndex: 0, setNumber: n + 1, setType: .working, weightKg: 70, reps: 8,
                isCompleted: true, createdAt: Int64(21_000 + n * 1000), updatedAt: Int64(21_000 + n * 1000)
            ))
        }
        let completedSession = try workoutRepo.completeSession(id: session.id, endedAt: 40_000, notes: "胸肌泵感十足")
        #expect(completedSession.totalVolumeKg == 1680.0)

        let recentSets = try workoutRepo.fetchCompletedSets(sinceMs: 0)
        let heatmap = MuscleHeatmapCalculator.compute7DayScores(sets: recentSets)
        #expect(heatmap[.chest]?.effectiveSets == 3.0)
        #expect(heatmap[.chest]?.heatLevel == 2)

        // 4. Nutrition (seeded food + quick kcal + copy breakfast) & 1-tap water + undo
        let nutritionRepo = NutritionRepository(db: db)
        let chicken = try #require(try nutritionRepo.searchFoods(query: "鸡胸肉", favoritesOnly: false).first)
        _ = try nutritionRepo.addMealEntry(MealEntry(
            id: "m-breakfast", dateKey: "2026-12-21", mealType: .breakfast,
            foodItemId: chicken.id, foodNameSnapshot: chicken.name, servingGrams: 200,
            kcal: chicken.kcalPer100g * 2, proteinG: chicken.proteinG * 2,
            carbsG: chicken.carbsG * 2, fatG: chicken.fatG * 2,
            createdAt: 50_000, updatedAt: 50_000
        ))
        _ = try nutritionRepo.addMealEntry(MealEntry(
            id: "m-quick", dateKey: "2026-12-21", mealType: .lunch,
            foodItemId: nil, foodNameSnapshot: "牛肉轻食碗", servingGrams: 1,
            kcal: 550, proteinG: 35, carbsG: 60, fatG: 14,
            createdAt: 60_000, updatedAt: 60_000
        ))
        let copiedNextDay = try nutritionRepo.copyMealGroup(
            fromDateKey: "2026-12-21", mealType: .breakfast, toDateKey: "2026-12-22", nowMs: 65_000
        )
        #expect(copiedNextDay.count == 1)

        let waterRepo = WaterRepository(db: db)
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 250, loggedAt: 70_000)
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 500, loggedAt: 71_000)
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 200, loggedAt: 72_000)
        _ = try waterRepo.undoLatestWater(dateKey: "2026-12-21", at: 73_000)
        #expect(try waterRepo.dailyWaterTotalMl(dateKey: "2026-12-21") == 750)

        // 5. HealthKit weight, deduplicated cross-midnight sleep, & isolated external run
        let healthRepo = HealthMetricsRepository(db: db)
        try healthRepo.upsertExternalBodyMetric(BodyMetric(
            id: "hk-wt", dateKey: "2026-12-21", metricType: .weightKg, value: 75.6,
            unit: "kg", source: "healthkit", externalId: "hk-weight-uuid-1",
            createdAt: 80_000, updatedAt: 80_000
        ))
        try healthRepo.upsertSleepLog(SleepLog(
            id: "hk-sl-1", dateKey: "2026-12-21", startAt: 1000, endAt: 2000,
            totalMinutes: 460, deepMinutes: 100, remMinutes: 110, coreMinutes: 250,
            source: "healthkit", externalId: "sleep-2026-12-21",
            createdAt: 81_000, updatedAt: 81_000
        ))
        try healthRepo.upsertExternalActivity(ExternalActivity(
            id: "hk-run", dateKey: "2026-12-21", activityType: "running",
            durationSec: 1800, activeKcal: 350, distanceM: 5000,
            source: "healthkit", externalId: "hk-run-uuid-1",
            startedAt: 82_000, createdAt: 82_000, updatedAt: 82_000
        ))

        // Confirm fixed daily calorie target unaffected by 350 kcal external run
        let summary = NutritionCalculator.dailySummary(
            entries: try nutritionRepo.fetchMealEntries(dateKey: "2026-12-21"),
            waterLogs: try waterRepo.fetchWaterLogs(dateKey: "2026-12-21"),
            profile: profile
        )
        #expect(summary.targetKcal == targets.dailyKcal)
        #expect(summary.totalWaterMl == 750)

        // 6. Export SQLite backup + JSON archive, mutate live DB, restore SQLite backup, verify parity
        let backupService = BackupService()
        try backupService.exportSQLiteBackup(from: db, to: backupURL)
        let jsonArchiveData = try backupService.exportJSONArchive(from: db)
        let jsonArchive = try JSONDecoder().decode(PulseLogJSONArchive.self, from: jsonArchiveData)
        #expect(jsonArchive.workoutSessions.count == 1)
        #expect(jsonArchive.mealEntries.count == 3)
        #expect(jsonArchive.externalActivities.count == 1)

        // Mutate live DB
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 1000, loggedAt: 99_000)
        db.close()

        let restoredDB = try backupService.restoreSQLiteBackup(from: backupURL, replacing: livePath)
        defer { restoredDB.close() }
        #expect(try WaterRepository(db: restoredDB).dailyWaterTotalMl(dateKey: "2026-12-21") == 750)
        #expect(try ExerciseRepository(db: restoredDB).countAll() == 697)
        #expect(try WorkoutRepository(db: restoredDB).fetchSessions(fromMs: 0, toMs: 100_000).first?.totalVolumeKg == 1680.0)
    }
}
