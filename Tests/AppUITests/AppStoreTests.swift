import Foundation
import SwiftUI
import Testing
@testable import CoreDomain
@testable import LocalDatabase
@testable import MoveKitCatalog
@testable import HealthBridge
@testable import AppUI

@Suite("AppStore & MuscleMapView Tests")
@MainActor
struct AppStoreTests {
    @Test("Bootstrap seeds 697 exercises, 3 templates, 167 foods, 16-muscle geometry, and default profile")
    func testBootstrapSeedsCatalogTemplatesFoodsAndDefaultProfile() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        #expect(store.exerciseCount == 697)
        #expect(store.templates.count == 3)
        #expect(store.foodCount >= 160)
        #expect(store.muscleMap?.coveredMuscles.count == 16)
        #expect(store.userProfile.dailyKcalTarget == 2000)
        #expect(store.userProfile.dailyWaterMlTarget == 2000)
    }

    @Test("One-tap water add and undo updates AppStore state immediately")
    func testQuickWaterAddAndUndoUpdatesStateInOneCall() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        try store.addQuickWater(250)
        try store.addQuickWater(500)
        #expect(store.todayWaterMl == 750)

        try store.undoLatestWater()
        #expect(store.todayWaterMl == 250)
    }

    @Test("Restoring SQLite backup rebinds live database and refreshes all AppStore state")
    func testRestoreBackupRebindsLiveDatabaseAndRefreshesState() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-appstore-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let livePath = tmpDir.appendingPathComponent("live.sqlite").path
        let backupURL = tmpDir.appendingPathComponent("backup.sqlite")

        let db = try AppDatabase.open(atPath: livePath)
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        try store.addQuickWater(400)
        #expect(store.todayWaterMl == 400)

        try store.exportSQLiteBackup(to: backupURL)

        // Mutate state after backup
        try store.addQuickWater(900)
        #expect(store.todayWaterMl == 1300)

        // Restore atomically via AppStore
        try store.restoreBackup(from: backupURL)
        #expect(store.todayWaterMl == 400)

        // Subsequent writes succeed on the newly reopened DB
        try store.addQuickWater(200)
        #expect(store.todayWaterMl == 600)
    }

    @Test("MusclePathShape converts all 16 MoveKit muscles into non-empty SwiftUI Paths")
    func testMusclePathBuilderConvertsAll16MusclesWithoutEmptyBounds() throws {
        let geometry = try MuscleMapGeometry.loadBundled()
        let rect = CGRect(x: 0, y: 0, width: 240, height: 520)

        for muscle in MuscleGroup.allCases {
            let paths = geometry.paths(for: muscle, side: .front) + geometry.paths(for: muscle, side: .back)
            #expect(!paths.isEmpty)
            for cmds in paths {
                let shape = MusclePathShape(commands: cmds)
                let built = shape.path(in: rect)
                #expect(!built.boundingRect.isEmpty, "Empty path bounds for \(muscle.rawValue)")
            }
        }
    }

    @Test("Onboarding TDEE save, quick calorie log, copy previous day meal, and Dashboard/Nutrition view creation")
    func testOnboardingAndNutritionFlows() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        try store.saveOnboardingTargets(
            sex: .male,
            birthYear: 1996,
            heightCm: 178,
            currentWeightKg: 76,
            activity: .moderate,
            goal: .cut
        )
        #expect(store.userProfile.onboardingDismissed == true)
        #expect(store.userProfile.dailyKcalTarget > 1800)
        #expect(store.latestWeightKg == 76.0)

        let yesterday = AppStore.previousDateKey(before: store.selectedDateKey)
        try store.addQuickCalorieMeal(name: "全麦吐司+牛奶", mealType: .breakfast, kcal: 380, proteinG: 18, carbsG: 50, fatG: 10, dateKey: yesterday)
        let copiedCount = try store.copyPreviousDayMeal(mealType: .breakfast)
        #expect(copiedCount == 1)
        #expect(store.todaySummary.totalKcal == 380)

        try store.addQuickWater(300)
        let waterId = try #require(store.selectedDayWaterLogs.last?.id)
        try store.deleteWaterLog(id: waterId)
        #expect(store.todayWaterMl == 0)

        // Ensure SwiftUI views compile and instantiate cleanly
        _ = DashboardView(store: store, onSwitchToNutrition: {}, onSwitchToWorkout: {})
        _ = NutritionView(store: store)
    }

    @Test("Active workout session handles all 4 tracking modes, triggers rest timer on 1-tap complete, and builds summary")
    func testActiveWorkoutFlowAndTrackingColumns() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        // Verify all 4 tracking modes map to distinct column specs (Review Focus #3)
        #expect(WorkoutTrackingColumns.spec(for: .weightedReps).primaryLabel == "kg")
        #expect(WorkoutTrackingColumns.spec(for: .weightedReps).secondaryLabel == "次")
        #expect(WorkoutTrackingColumns.spec(for: .bodyweightReps).primaryLabel == "+kg")
        #expect(WorkoutTrackingColumns.spec(for: .bodyweightReps).secondaryLabel == "次")
        #expect(WorkoutTrackingColumns.spec(for: .duration).primaryLabel == "秒")
        #expect(WorkoutTrackingColumns.spec(for: .cardio).primaryLabel == "秒")
        #expect(WorkoutTrackingColumns.spec(for: .cardio).secondaryLabel == "米")

        let first = try #require(store.templates.first)
        try store.startWorkout(from: first.0, items: first.1)
        #expect(store.activeSession != nil)
        #expect(store.activeExerciseGroups.count == first.1.count)

        // Completing a set triggers rest timer in 1 tap (Review Focus #5)
        var set0 = try #require(store.activeExerciseGroups.first?.sets.first)
        set0.weightKg = 60
        set0.reps = 10
        set0.isCompleted = true
        try store.updateActiveSet(set0)
        #expect(store.restTimerRemainingSec == store.userProfile.defaultRestSec)

        try store.finishActiveWorkout(notes: "状态不错")
        #expect(store.activeSession == nil)
        #expect(store.restTimerRemainingSec == 0)
        #expect(store.lastCompletedSummary?.session.totalVolumeKg == 600.0)
        #expect(store.lastCompletedSummary?.completedSetCount == 1)
        #expect(store.lastCompletedSummary?.workedPrimaryMuscles.isEmpty == false)

        _ = WorkoutTabView(store: store)
        _ = ActiveWorkoutView(store: store)
    }

    @Test("Trends range refresh, Settings attribution notice, and RootTabView creation")
    func testTrendsSettingsAndRootTabView() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        try store.logManualWeight(74.5)
        try store.logManualSleep(totalMinutes: 460)
        store.trendsRangeDays = 7
        try store.reloadTrends()
        #expect(store.weightTrendPoints.count == 1)
        #expect(store.sleepTrendLogs.count == 1)
        #expect(AppStore.moveKitAttributionNotice == "Exercise data by MoveKit (https://movekit.com), licensed under CC BY 4.0.")

        _ = TrendsView(store: store)
        _ = SettingsView(store: store)
        _ = RootTabView(store: store)
    }
}
