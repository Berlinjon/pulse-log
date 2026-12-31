import Foundation
import Observation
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
            birthMonth: 11,
            heightCm: 178,
            currentWeightKg: 76,
            activity: .moderate,
            goal: .cut
        )
        #expect(store.userProfile.onboardingDismissed == true)
        #expect(store.userProfile.birthYear == 1996)
        #expect(store.userProfile.birthMonth == 11)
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
        _ = SetActionCountdownBar(controller: SetActionTimerController())
    }

    @Test("Set action countdown logic computes ring fraction, smart per-exercise durations, and 3-2-1 + 0 cues")
    func testSetActionCountdownLogic() {
        #expect(SetCountdownLogic.remainingFraction(remainingSec: 45, totalSec: 45) == 1.0)
        #expect(SetCountdownLogic.remainingFraction(remainingSec: 22.5, totalSec: 45) == 0.5)
        #expect(SetCountdownLogic.remainingFraction(remainingSec: 0, totalSec: 45) == 0.0)
        #expect(SetCountdownLogic.remainingFraction(remainingSec: -5, totalSec: 45) == 0.0)

        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 5, currentWholeSec: 4) == .none)
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 4, currentWholeSec: 3) == .countdownTick(3))
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 3, currentWholeSec: 3) == .none)
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 3, currentWholeSec: 2) == .countdownTick(2))
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 2, currentWholeSec: 1) == .countdownTick(1))
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 1, currentWholeSec: 0) == .finished)
        #expect(SetCountdownLogic.cueForTransition(previousWholeSec: 0, currentWholeSec: 0) == .none)

        #expect(SetCountdownLogic.formattedTime(seconds: 45) == "45s")
        #expect(SetCountdownLogic.formattedTime(seconds: 90) == "1:30")

        // Option 1A: duration exercise uses durationSec, rep exercise estimates reps * 3.5 rounded up to 5s, saved override wins
        let repExercise = Exercise(
            id: "ex-rep",
            slug: "kettlebell-swing",
            nameZh: "壶铃摇摆",
            nameEn: "Kettlebell Swing",
            aliases: [],
            descriptionZh: "",
            primaryMuscles: [.glutes],
            secondaryMuscles: [.hamstrings],
            equipment: ["kettlebell"],
            movementPatterns: ["hinge"],
            difficulty: "intermediate",
            trackingType: .weightedReps,
            met: 6.0,
            isCustom: false,
            createdAt: 0,
            updatedAt: 0
        )
        let durExercise = Exercise(
            id: "ex-dur",
            slug: "front-plank",
            nameZh: "平板支撑",
            nameEn: "Front Plank",
            aliases: [],
            descriptionZh: "",
            primaryMuscles: [.glutes],
            secondaryMuscles: [],
            equipment: ["bodyweight"],
            movementPatterns: ["core"],
            difficulty: "beginner",
            trackingType: .duration,
            met: 4.0,
            isCustom: false,
            createdAt: 0,
            updatedAt: 0
        )
        let set10 = WorkoutSet(id: "s1", sessionId: "sess", exerciseId: "ex-rep", orderIndex: 0, setNumber: 1, setType: .working, weightKg: 16, reps: 10, durationSec: nil, distanceM: nil, isCompleted: false, createdAt: 0, updatedAt: 0)
        let set12 = WorkoutSet(id: "s2", sessionId: "sess", exerciseId: "ex-rep", orderIndex: 0, setNumber: 2, setType: .working, weightKg: 16, reps: 12, durationSec: nil, distanceM: nil, isCompleted: false, createdAt: 0, updatedAt: 0)
        let setPlank = WorkoutSet(id: "s3", sessionId: "sess", exerciseId: "ex-dur", orderIndex: 1, setNumber: 1, setType: .working, weightKg: nil, reps: nil, durationSec: 75, distanceM: nil, isCompleted: false, createdAt: 0, updatedAt: 0)

        #expect(SetCountdownLogic.recommendedDuration(for: repExercise, set: set10, savedOverrides: [:]) == 35)
        #expect(SetCountdownLogic.recommendedDuration(for: repExercise, set: set12, savedOverrides: [:]) == 45)
        #expect(SetCountdownLogic.recommendedDuration(for: durExercise, set: setPlank, savedOverrides: [:]) == 75)
        #expect(SetCountdownLogic.recommendedDuration(for: repExercise, set: set12, savedOverrides: ["ex-rep": 50]) == 50)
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

    @Test("Review regression: failed restore keeps active workout, successful restore rebinds health source, 7d range preserves latest weight, and duration template skips reps")
    func testPhase2ReviewRegressions() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-p2-reg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        final class SpyHealthSource: HealthDataSourceProtocol, HealthDataSourceDatabaseRebindable, @unchecked Sendable {
            var reboundPaths: [String?] = []
            func rebind(database: AppDatabase) { reboundPaths.append(database.databasePath) }
            func requestAuthorization() async throws -> Bool { false }
            func syncRecentBodyMetricsAndSleep(days: Int) async throws {}
            func writeWorkoutSession(_ session: WorkoutSession) async throws -> String? { nil }
            func writeWaterLog(_ log: WaterLog) async throws -> String? { nil }
            func writeBodyMetric(_ metric: BodyMetric) async throws -> String? { nil }
        }

        let livePath = tmpDir.appendingPathComponent("live.sqlite").path
        let backupURL = tmpDir.appendingPathComponent("valid-backup.sqlite")
        let corruptURL = tmpDir.appendingPathComponent("corrupt.sqlite")
        try "not-sqlite".data(using: .utf8)!.write(to: corruptURL)

        let spy = SpyHealthSource()
        let db = try AppDatabase.open(atPath: livePath)
        let store = try AppStore(database: db, healthDataSource: spy)
        try store.bootstrapCatalogIfNeeded()

        // 1. Weight logged 15 days ago stays visible on Dashboard even when trendsRangeDays == 7
        let oldDate = DateKey.from(Date().addingTimeInterval(-15 * 86400))
        try store.logManualWeight(73.5, dateKey: oldDate)
        store.trendsRangeDays = 7
        try store.reloadTrends()
        #expect(store.latestWeightKg == 73.5)

        // 2. Sleep logs deduplicate per dateKey (preferring healthkit over manual) for Trends bar chart
        let todayKey = DateKey.from(Date())
        try store.logManualSleep(totalMinutes: 400, dateKey: todayKey)
        try store.healthRepo.upsertSleepLog(SleepLog(
            id: "hk-sl", dateKey: todayKey, startAt: 1000, endAt: 2000,
            totalMinutes: 470, source: "healthkit", externalId: "sleep-\(todayKey)",
            createdAt: 2000, updatedAt: 2000
        ))
        try store.reloadTrends()
        #expect(store.sleepTrendLogs.filter { $0.dateKey == todayKey }.count == 1)
        #expect(store.sleepTrendLogs.first { $0.dateKey == todayKey }?.totalMinutes == 470)

        // 3. Template containing a duration exercise (.duration) does NOT seed defaultReps = 10
        let plank = try #require(try store.exerciseRepo.fetchBySlug("front-plank"))
        #expect(plank.trackingType == .duration)
        let durTpl = WorkoutTemplate(id: "tpl-plank", name: "核心平板", createdAt: 1000, updatedAt: 1000)
        let durItem = WorkoutTemplateItem(id: "ti-plank", templateId: "tpl-plank", exerciseId: plank.id, orderIndex: 0, defaultSets: 2, defaultReps: 10, createdAt: 1000, updatedAt: 1000)
        try store.workoutRepo.saveTemplate(durTpl, items: [durItem])
        try store.startWorkout(from: durTpl, items: [durItem])
        let plankSet = try #require(store.activeExerciseGroups.first?.sets.first)
        #expect(plankSet.reps == nil)
        #expect(plankSet.durationSec == 60)

        // 4. Failed backup restore must NOT wipe the active workout session
        #expect(throws: Error.self) {
            try store.restoreBackup(from: corruptURL)
        }
        #expect(store.activeSession != nil)

        // 5. Valid backup restore MUST rebind healthDataSource to reopened DB
        try store.exportSQLiteBackup(to: backupURL)
        try store.restoreBackup(from: backupURL)
        #expect(spy.reboundPaths.count == 1)
        #expect(spy.reboundPaths.first == livePath)
    }

    @Test("Shortcuts URL import populates swimming workout, sleep (preferred over manual), and weight")
    func testShortcutsURLImportIntoAppStore() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db)
        let todayKey = DateKey.from(Date())

        try store.logManualSleep(totalMinutes: 360, dateKey: todayKey)
        let url = try #require(URL(
            string: "pulselog://sync?date=\(todayKey)&sleep_min=465&deep_min=95&weight_kg=69.5&workout=swimming&duration_min=45&distance_m=1500&kcal=380"
        ))
        let result = store.handleIncomingURL(url)
        #expect(result?.totalImported == 3)
        #expect(store.latestSleepLog?.source == "shortcuts")
        #expect(store.latestSleepLog?.totalMinutes == 465)
        #expect(store.latestWeightKg == 69.5)
        #expect(store.latestBMI == nil) // no height set yet

        var profile = store.userProfile
        profile.heightCm = 175
        try store.updateProfile(profile)
        #expect(store.latestBMI?.formattedValue == "22.7")
        #expect(store.latestBMI?.category == .normal)
        #expect(store.todayExternalActivities.first?.activityType == "游泳")
        #expect(store.todayExternalActivities.first?.distanceM == 1500)
    }

    @Test("Health sync updates lastHealthSyncAt on success and flags Motion permission denial cleanly")
    func testHealthSyncStatesAndPermissionDenial() async throws {
        struct MockHealthSource: HealthDataSourceProtocol {
            let state: HealthAuthorizationState
            let grant: Bool
            let steps: DailyPedometerSummary?
            let shouldThrow: Bool

            var authorizationState: HealthAuthorizationState { state }
            func requestAuthorization() async throws -> Bool { grant }
            func syncRecentBodyMetricsAndSleep(days: Int) async throws {
                if shouldThrow {
                    throw NSError(domain: "PulseLogTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "测试同步异常"])
                }
            }
            func fetchTodayPedometerSummary() async -> DailyPedometerSummary? { steps }
            func writeWorkoutSession(_ session: WorkoutSession) async throws -> String? { nil }
            func writeWaterLog(_ log: WaterLog) async throws -> String? { nil }
            func writeBodyMetric(_ metric: BodyMetric) async throws -> String? { nil }
        }

        // 1. Authorized sync updates pedometer + lastHealthSyncAt + clears error flag
        let okSource = MockHealthSource(
            state: .authorized,
            grant: true,
            steps: DailyPedometerSummary(dateKey: DateKey.from(Date()), steps: 6420, distanceM: 4850, floorsAscended: 8),
            shouldThrow: false
        )
        let okStore = try AppStore(database: AppDatabase.makeInMemory(), healthDataSource: okSource)
        await okStore.connectAndSyncHealthKit()
        #expect(okStore.isSyncingHealth == false)
        #expect(okStore.healthSyncDidFail == false)
        #expect(okStore.isMotionPermissionDenied == false)
        #expect(okStore.lastHealthSyncAt != nil)
        #expect(okStore.lastHealthSyncFormatted != nil)
        #expect(okStore.todayPedometer?.steps == 6420)

        // 2. Denied Motion & Fitness permission exposes isMotionPermissionDenied for Settings redirect CTA
        let deniedSource = MockHealthSource(state: .denied, grant: false, steps: nil, shouldThrow: false)
        let deniedStore = try AppStore(database: AppDatabase.makeInMemory(), healthDataSource: deniedSource)
        await deniedStore.connectAndSyncHealthKit()
        #expect(deniedStore.isSyncingHealth == false)
        #expect(deniedStore.isMotionPermissionDenied == true)
        #expect(deniedStore.healthSyncDidFail == true)
        #expect(deniedStore.lastHealthSyncAt == nil)

        // 3. Thrown error surfaces status cleanly
        let errSource = MockHealthSource(state: .authorized, grant: true, steps: nil, shouldThrow: true)
        let errStore = try AppStore(database: AppDatabase.makeInMemory(), healthDataSource: errSource)
        await errStore.connectAndSyncHealthKit()
        #expect(errStore.isSyncingHealth == false)
        #expect(errStore.healthSyncDidFail == true)
        #expect(errStore.healthSyncStatusText.contains("测试同步异常"))
    }

    @Test("Workout lifecycle: crash/relaunch restores active session, finish drops incomplete sets, reopen & discard work cleanly")
    func testWorkoutLifecycleRecoveryDiscardReopenAndIncompleteCleanup() throws {
        let db = try AppDatabase.makeInMemory()
        let store1 = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store1.bootstrapCatalogIfNeeded()

        let tpl = try #require(store1.templates.first)
        try store1.startWorkout(from: tpl.0, items: tpl.1)
        let sessionId = try #require(store1.activeSession?.id)

        // Complete set 1 only (leave remaining sets uncompleted)
        var set0 = try #require(store1.activeExerciseGroups.first?.sets.first)
        set0.weightKg = 80
        set0.reps = 8
        set0.isCompleted = true
        try store1.updateActiveSet(set0)

        // 1. Simulate app force-quit & relaunch with a fresh AppStore over the same DB
        let store2 = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store2.reloadAll()
        #expect(store2.activeSession?.id == sessionId)
        let restoredFirstSet = try #require(store2.activeExerciseGroups.first?.sets.first)
        #expect(restoredFirstSet.isCompleted == true)
        #expect(restoredFirstSet.weightKg == 80)
        #expect(restoredFirstSet.reps == 8)

        // 2. Finish workout: only the 1 completed set is kept in history
        try store2.finishActiveWorkout(notes: "测试提前完成")
        #expect(store2.activeSession == nil)
        #expect(store2.recentCompletedSessions.first?.id == sessionId)
        let savedGroups = store2.fetchSessionDetail(sessionId: sessionId)
        #expect(savedGroups.count == 1)
        #expect(savedGroups.first?.sets.count == 1)
        #expect(savedGroups.first?.sets.first?.isCompleted == true)

        // 3. Reopen completed workout from history to append another set
        let completedSession = try #require(store2.recentCompletedSessions.first)
        try store2.reopenWorkoutSession(completedSession)
        #expect(store2.activeSession?.id == sessionId)
        #expect(store2.isShowingActiveWorkout == true)
        #expect(store2.activeExerciseGroups.count == 1)

        // 4. Discard active workout removes it completely from active & history
        try store2.discardActiveWorkout()
        #expect(store2.activeSession == nil)
        #expect(store2.recentCompletedSessions.contains(where: { $0.id == sessionId }) == false)
    }

    @Test("Partial template finish exposes today's progress and resumes with completed sets + remaining template sets")
    func testResumePartialTemplateWorkout() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let tpl = try #require(store.templates.first)
        let plannedTotal = tpl.1.reduce(0) { $0 + max(1, $1.defaultSets) }
        #expect(plannedTotal > 1)

        try store.startWorkout(from: tpl.0, items: tpl.1)
        let originalSessionId = try #require(store.activeSession?.id)

        // Complete only the first set and finish early
        var set0 = try #require(store.activeExerciseGroups.first?.sets.first)
        set0.weightKg = 50
        set0.reps = 12
        set0.isCompleted = true
        try store.updateActiveSet(set0, triggerRestTimerIfCompleted: false)
        try store.finishActiveWorkout(notes: "先练一部分")

        // Template should report partial progress
        let partial = try #require(store.recentPartialProgress(for: tpl.0, items: tpl.1))
        #expect(partial.session.id == originalSessionId)
        #expect(partial.completedSets == 1)
        #expect(partial.plannedSets == plannedTotal)
        #expect(partial.remainingSets == plannedTotal - 1)

        // Resuming preserves the completed set and restores all remaining template exercises/sets
        try store.resumePartialTemplateWorkout(session: partial.session, template: tpl.0, items: tpl.1)
        #expect(store.activeSession?.id == originalSessionId)
        #expect(store.activeExerciseGroups.count == tpl.1.count)

        let totalRestoredSets = store.activeExerciseGroups.reduce(0) { $0 + $1.sets.count }
        let completedRestoredSets = store.activeExerciseGroups.reduce(0) { acc, g in
            acc + g.sets.filter(\.isCompleted).count
        }
        #expect(totalRestoredSets == plannedTotal)
        #expect(completedRestoredSets == 1)
        #expect(store.activeExerciseGroups.first?.sets.first?.weightKg == 50)
        #expect(store.activeExerciseGroups.first?.sets.first?.isCompleted == true)

        // Complete all remaining sets and finish; partial progress should now clear
        for group in store.activeExerciseGroups {
            for var s in group.sets where !s.isCompleted {
                s.isCompleted = true
                try store.updateActiveSet(s, triggerRestTimerIfCompleted: false)
            }
        }
        try store.finishActiveWorkout()
        #expect(store.recentPartialProgress(for: tpl.0, items: tpl.1) == nil)
    }

    @Test("Red resume banners continue partial progress and recover when an empty duplicate active session exists")
    func testRedBannerResumesPartialAndRecoversFromEmptyDuplicateActiveSession() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let tpl = try #require(store.templates.first)
        let plannedTotal = tpl.1.reduce(0) { $0 + max(1, $1.defaultSets) }

        // 1. Complete 1 set and finish early
        try store.startWorkout(from: tpl.0, items: tpl.1)
        let partialSessionId = try #require(store.activeSession?.id)
        var set0 = try #require(store.activeExerciseGroups.first?.sets.first)
        set0.weightKg = 20
        set0.reps = 10
        set0.isCompleted = true
        try store.updateActiveSet(set0, triggerRestTimerIfCompleted: false)
        try store.finishActiveWorkout(notes: "先练一组")

        // latestPartialProgress surfaces the partial session for both red banners
        let latest = try #require(store.latestPartialProgress())
        #expect(latest.template.id == tpl.0.id)
        #expect(latest.progress.session.id == partialSessionId)
        #expect(latest.progress.completedSets == 1)
        #expect(latest.progress.plannedSets == plannedTotal)

        // 2. Simulate an accidental 0-set fresh start of the same template (then collapsed)
        try store.startWorkout(from: tpl.0, items: tpl.1)
        let emptyDuplicateId = try #require(store.activeSession?.id)
        #expect(emptyDuplicateId != partialSessionId)
        store.isShowingActiveWorkout = false

        // Clicking either red banner discards the 0-set duplicate and resumes the 1/20 partial session
        try store.resumeActiveOrLatestPartialWorkout()
        #expect(store.activeSession?.id == partialSessionId)
        #expect(store.isShowingActiveWorkout == true)
        let resumedCompleted = store.activeExerciseGroups.reduce(0) { acc, group in
            acc + group.sets.filter(\.isCompleted).count
        }
        #expect(resumedCompleted == 1)
        #expect(store.recentCompletedSessions.contains(where: { $0.id == emptyDuplicateId }) == false)

        // 3. Finish partially again (activeSession == nil), then click red banner -> resumes directly
        try store.finishActiveWorkout()
        #expect(store.activeSession == nil)
        try store.resumeActiveOrLatestPartialWorkout()
        #expect(store.activeSession?.id == partialSessionId)
        #expect(store.isShowingActiveWorkout == true)
    }

    @Test("Restoring a legacy v1 SQLite backup into a live v2 AppStore runs v2 migration, preserves data, and supports birthMonth updates")
    func testRestoreLegacyV1BackupIntoLiveV2AppStoreMigratesAndPreservesData() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-v1-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let legacyBackupURL = tmpDir.appendingPathComponent("legacy-v1-backup.sqlite")
        let livePath = tmpDir.appendingPathComponent("live-v2.sqlite").path
        let todayKey = DateKey.from(Date())

        // 1. Construct a realistic legacy v1 SQLite backup (no birth_month column, only v1_initial in schema_migrations)
        do {
            let seedDB = try AppDatabase.open(atPath: legacyBackupURL.path)
            let profileRepo = UserProfileRepository(db: seedDB)
            var legacyProfile = try profileRepo.fetchOrCreateDefault()
            legacyProfile.biologicalSex = .male
            legacyProfile.birthYear = 1993
            legacyProfile.heightCm = 179
            legacyProfile.dailyKcalTarget = 2250
            legacyProfile.dailyWaterMlTarget = 2600
            legacyProfile.onboardingDismissed = true
            try profileRepo.update(legacyProfile)

            try WaterRepository(db: seedDB).addWater(
                dateKey: todayKey,
                amountMl: 650,
                loggedAt: DateKey.nowUnixMs()
            )
            seedDB.close()

            let conn = try SQLiteConnection(path: legacyBackupURL.path)
            defer { conn.close() }
            try conn.executeScript("""
            PRAGMA journal_mode = DELETE;
            BEGIN IMMEDIATE;
            CREATE TABLE user_profile_v1 (
                id TEXT PRIMARY KEY NOT NULL,
                biological_sex TEXT,
                birth_year INTEGER,
                height_cm REAL,
                activity_level TEXT,
                goal_type TEXT,
                target_weight_kg REAL,
                daily_kcal_target INTEGER NOT NULL DEFAULT 2000,
                protein_target_g INTEGER NOT NULL DEFAULT 150,
                carbs_target_g INTEGER NOT NULL DEFAULT 200,
                fat_target_g INTEGER NOT NULL DEFAULT 65,
                daily_water_ml_target INTEGER NOT NULL DEFAULT 2000,
                daily_sleep_min_target INTEGER NOT NULL DEFAULT 450,
                default_rest_sec INTEGER NOT NULL DEFAULT 90,
                unit_system TEXT NOT NULL DEFAULT 'metric',
                onboarding_dismissed INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER,
                sync_status TEXT NOT NULL DEFAULT 'pending'
            );
            INSERT INTO user_profile_v1 (
                id, biological_sex, birth_year, height_cm, activity_level, goal_type, target_weight_kg,
                daily_kcal_target, protein_target_g, carbs_target_g, fat_target_g,
                daily_water_ml_target, daily_sleep_min_target, default_rest_sec,
                unit_system, onboarding_dismissed, created_at, updated_at, deleted_at, sync_status
            )
            SELECT
                id, biological_sex, birth_year, height_cm, activity_level, goal_type, target_weight_kg,
                daily_kcal_target, protein_target_g, carbs_target_g, fat_target_g,
                daily_water_ml_target, daily_sleep_min_target, default_rest_sec,
                unit_system, onboarding_dismissed, created_at, updated_at, deleted_at, sync_status
            FROM user_profile;
            DROP TABLE user_profile;
            ALTER TABLE user_profile_v1 RENAME TO user_profile;
            DELETE FROM schema_migrations WHERE identifier != 'v1_initial';
            COMMIT;
            """)

            let legacyCols = Set(
                try conn.query("PRAGMA table_info(user_profile);").compactMap { $0.string("name") }
            )
            #expect(!legacyCols.contains("birth_month"))
            let legacyMigrations = try conn.query("SELECT identifier FROM schema_migrations ORDER BY identifier;")
                .compactMap { $0.string("identifier") }
            #expect(legacyMigrations == [AppDatabase.v1SchemaVersion])
        }

        // 2. Open a live v2 AppStore with distinct state before restore
        let liveDB = try AppDatabase.open(atPath: livePath)
        let store = try AppStore(database: liveDB, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()
        try store.addQuickWater(100)
        var liveProfile = store.userProfile
        liveProfile.birthMonth = 3
        liveProfile.dailyKcalTarget = 1800
        try store.updateProfile(liveProfile)
        #expect(store.todayWaterMl == 100)
        #expect(store.userProfile.birthMonth == 3)

        // 3. Restore legacy v1 backup into live v2 AppStore -> v2 migration runs automatically
        try store.restoreBackup(from: legacyBackupURL)

        let appliedMigrations: [String] = try store.database.read { conn in
            try conn.query("SELECT identifier FROM schema_migrations ORDER BY identifier;")
                .compactMap { $0.string("identifier") }
        }
        #expect(appliedMigrations == AppDatabase.knownMigrations)

        let upgradedCols: Set<String> = try store.database.read { conn in
            Set(try conn.query("PRAGMA table_info(user_profile);").compactMap { $0.string("name") })
        }
        #expect(upgradedCols.contains("birth_month"))

        // Legacy profile and water logs are preserved
        #expect(store.userProfile.birthYear == 1993)
        #expect(store.userProfile.birthMonth == nil)
        #expect(store.userProfile.dailyKcalTarget == 2250)
        #expect(store.userProfile.dailyWaterMlTarget == 2600)
        #expect(store.userProfile.onboardingDismissed == true)
        #expect(store.todayWaterMl == 650)

        // Subsequent birthMonth update persists cleanly on the migrated DB
        var updatedProfile = store.userProfile
        updatedProfile.birthMonth = 9
        try store.updateProfile(updatedProfile)
        #expect(store.userProfile.birthMonth == 9)
        #expect(try store.profileRepo.fetchOrCreateDefault().birthMonth == 9)
    }

    @Test("Partial workout progress excludes yesterday's session and preserves completed sets after template edits/deletions")
    func testPartialProgressYesterdayIsolationAndTemplateEditPreservation() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let tpl = try #require(store.templates.first)
        #expect(tpl.1.count >= 2)

        // 1. Partial session from yesterday (> 12h ago) must not leak into today's latestPartialProgress()
        try store.startWorkout(from: tpl.0, items: tpl.1)
        let yesterdaySessionId = try #require(store.activeSession?.id)
        var yesterdaySet = try #require(store.activeExerciseGroups.first?.sets.first)
        yesterdaySet.weightKg = 55
        yesterdaySet.reps = 10
        yesterdaySet.isCompleted = true
        try store.updateActiveSet(yesterdaySet, triggerRestTimerIfCompleted: false)
        try store.finishActiveWorkout(notes: "昨日部分完成")

        #expect(store.latestPartialProgress()?.progress.session.id == yesterdaySessionId)

        let thirtyHoursMs: Int64 = 30 * 3600 * 1000
        try store.database.write { conn in
            try conn.execute(
                """
                UPDATE workout_sessions
                SET started_at = started_at - ?, ended_at = ended_at - ?, updated_at = updated_at - ?
                WHERE id = ?;
                """,
                arguments: [
                    .int64(thirtyHoursMs),
                    .int64(thirtyHoursMs),
                    .int64(thirtyHoursMs),
                    .text(yesterdaySessionId),
                ]
            )
        }
        try store.reloadAll()

        #expect(store.latestPartialProgress() == nil)
        #expect(store.recentPartialProgress(for: tpl.0, items: tpl.1) == nil)

        // 2. Editing/deleting exercises in a template after partial finish preserves already-completed sets on resume
        try store.startWorkout(from: tpl.0, items: tpl.1)
        let todaySessionId = try #require(store.activeSession?.id)
        #expect(store.activeExerciseGroups.count >= 2)

        let deletedExerciseId = store.activeExerciseGroups[0].exercise.id
        var ex0Set = try #require(store.activeExerciseGroups[0].sets.first)
        ex0Set.weightKg = 75
        ex0Set.reps = 8
        ex0Set.isCompleted = true
        try store.updateActiveSet(ex0Set, triggerRestTimerIfCompleted: false)

        let editedExerciseId = store.activeExerciseGroups[1].exercise.id
        var ex1Set = try #require(store.activeExerciseGroups[1].sets.first)
        ex1Set.weightKg = 40
        ex1Set.reps = 12
        ex1Set.isCompleted = true
        try store.updateActiveSet(ex1Set, triggerRestTimerIfCompleted: false)

        try store.finishActiveWorkout(notes: "编辑模板前部分完成")

        // Delete the first exercise from the template and increase defaultSets on the second exercise
        let targetEditedSets = max(4, tpl.1[1].defaultSets + 1)
        let editedItems: [WorkoutTemplateItem] = tpl.1.dropFirst().enumerated().map { idx, item in
            var copy = item
            copy.orderIndex = idx
            if copy.exerciseId == editedExerciseId {
                copy.defaultSets = targetEditedSets
            }
            copy.updatedAt = DateKey.nowUnixMs()
            return copy
        }
        var editedTemplate = tpl.0
        editedTemplate.updatedAt = DateKey.nowUnixMs()
        try store.workoutRepo.saveTemplate(editedTemplate, items: editedItems)
        try store.reloadAll()

        let partial = try #require(store.recentPartialProgress(for: editedTemplate, items: editedItems))
        #expect(partial.session.id == todaySessionId)
        #expect(partial.completedSets == 1)

        try store.resumePartialTemplateWorkout(
            session: partial.session,
            template: editedTemplate,
            items: editedItems
        )

        #expect(store.activeSession?.id == todaySessionId)

        // Deleted template exercise's completed set is still preserved in activeExerciseGroups
        let preservedDeletedGroup = try #require(
            store.activeExerciseGroups.first(where: { $0.exercise.id == deletedExerciseId })
        )
        #expect(preservedDeletedGroup.sets.count == 1)
        #expect(preservedDeletedGroup.sets.first?.isCompleted == true)
        #expect(preservedDeletedGroup.sets.first?.weightKg == 75)
        #expect(preservedDeletedGroup.sets.first?.reps == 8)

        // Edited template exercise preserves its completed set and fills remaining sets up to the new target
        let editedGroup = try #require(
            store.activeExerciseGroups.first(where: { $0.exercise.id == editedExerciseId })
        )
        #expect(editedGroup.sets.count == targetEditedSets)
        #expect(editedGroup.sets.filter(\.isCompleted).count == 1)
        #expect(editedGroup.sets.first?.weightKg == 40)
        #expect(editedGroup.sets.first?.reps == 12)
        #expect(editedGroup.sets.filter { !$0.isCompleted }.count == targetEditedSets - 1)

        let totalCompleted = store.activeExerciseGroups.reduce(0) { acc, group in
            acc + group.sets.filter(\.isCompleted).count
        }
        #expect(totalCompleted == 2)
    }

    @Test("AppStore synchronizes AI Coach config state immediately across views")
    func testAICoachStateSynchronization() throws {
        let previousConfig = AICoachConfigStore.load()
        defer { AICoachConfigStore.save(previousConfig) }

        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())

        let disabled = AICoachConfiguration(isEnabled: false, preset: .ollama, baseURL: AICoachPreset.ollama.defaultBaseURL, model: AICoachPreset.ollama.defaultModel)
        store.updateAICoachConfig(disabled)
        #expect(store.isAICoachEnabled == false)
        #expect(store.isAICoachReady == false)

        var enabledOllama = disabled
        enabledOllama.isEnabled = true
        store.updateAICoachConfig(enabledOllama)
        #expect(store.isAICoachEnabled == true)
        #expect(store.isAICoachReady == true)

        _ = AICoachWorkoutSheet(store: store, initialMode: .chat)
        _ = AICoachWorkoutSheet(store: store, initialMode: .plan)
        _ = WorkoutTabView(store: store, onOpenAICoachPlan: {})
        _ = TrendsView(store: store, onOpenSettings: {})
        _ = DashboardView(store: store, onSwitchToNutrition: {}, onSwitchToWorkout: {}, onOpenSettings: {}, onOpenAICoach: {})
    }

    @Test("AppStore owns setActionTimer so it persists across collapse, exposes row phase, and resets on discard")
    func testSetActionTimerOwnedByAppStore() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let firstTemplate = try #require(store.templates.first)
        try store.startWorkout(from: firstTemplate.0, items: firstTemplate.1)
        let firstGroup = try #require(store.activeExerciseGroups.first)
        let firstSet = try #require(firstGroup.sets.first)

        store.setActionTimer.start(exercise: firstGroup.exercise, set: firstSet)
        #expect(store.setActionTimer.phase == .running)
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == .running)

        // Collapsing active workout sheet does not reset the timer
        store.isShowingActiveWorkout = false
        #expect(store.setActionTimer.phase == .running)
        #expect(store.setActionTimer.activeSetId == firstSet.id)

        // Pausing updates per-set phase to .paused
        store.setActionTimer.pause()
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == .paused)

        // Auto-complete callback completes the target set even while collapsed
        store.completeActiveSetById(firstSet.id)
        let updatedSet = store.activeExerciseGroups.first?.sets.first(where: { $0.id == firstSet.id })
        #expect(updatedSet?.isCompleted == true)

        // Discarding the workout resets the set timer cleanly
        try store.discardActiveWorkout()
        #expect(store.setActionTimer.phase == .idle)
        #expect(store.setActionTimer.activeSetId == nil)
    }

    @Test("Observing SetActionTimerController.phaseForSet notifies on start, pause, resume, and reset")
    func testSetActionTimerPhaseObservation() throws {
        final class ChangeFlag: @unchecked Sendable {
            var didChange = false
        }

        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let firstTemplate = try #require(store.templates.first)
        try store.startWorkout(from: firstTemplate.0, items: firstTemplate.1)
        let firstGroup = try #require(store.activeExerciseGroups.first)
        let firstSet = try #require(firstGroup.sets.first)

        // 1. Idle -> running triggers observation invalidation for the set
        let startFlag = ChangeFlag()
        let initialPhase = withObservationTracking {
            store.setActionTimer.phaseForSet(firstSet.id)
        } onChange: {
            startFlag.didChange = true
        }
        #expect(initialPhase == nil)
        store.setActionTimer.start(exercise: firstGroup.exercise, set: firstSet)
        #expect(startFlag.didChange == true)
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == .running)

        // 2. Running -> paused triggers observation invalidation
        let pauseFlag = ChangeFlag()
        let runningPhase = withObservationTracking {
            store.setActionTimer.phaseForSet(firstSet.id)
        } onChange: {
            pauseFlag.didChange = true
        }
        #expect(runningPhase == .running)
        store.setActionTimer.pause()
        #expect(pauseFlag.didChange == true)
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == .paused)

        // 3. Paused -> running triggers observation invalidation
        let resumeFlag = ChangeFlag()
        let pausedPhase = withObservationTracking {
            store.setActionTimer.phaseForSet(firstSet.id)
        } onChange: {
            resumeFlag.didChange = true
        }
        #expect(pausedPhase == .paused)
        store.setActionTimer.resume()
        #expect(resumeFlag.didChange == true)
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == .running)

        // 4. Running -> idle triggers observation invalidation
        let stopFlag = ChangeFlag()
        _ = withObservationTracking {
            store.setActionTimer.phaseForSet(firstSet.id)
        } onChange: {
            stopFlag.didChange = true
        }
        store.setActionTimer.stopAndReset()
        #expect(stopFlag.didChange == true)
        #expect(store.setActionTimer.phaseForSet(firstSet.id) == nil)
    }

    @Test("Switching statistics timezone persists, updates today dateKey, and refreshes daily water without restart")
    func testStatsTimeZoneSwitchPersistsAndRefreshesDailyState() async throws {
        let original = StatsTimeZoneStore.standard.load()
        defer { StatsTimeZoneStore.standard.save(original) }

        StatsTimeZoneStore.standard.save(.followSystem)
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        #expect(store.statsTimeZoneOption == .followSystem)
        try store.addQuickWater(250)
        #expect(store.todayWaterMl == 250)

        await store.updateStatsTimeZone(.chinaStandard)
        #expect(store.statsTimeZoneOption == .chinaStandard)
        #expect(StatsTimeZoneStore.standard.load() == .chinaStandard)
        #expect(store.statsTimeZone.identifier == "Asia/Shanghai")
        #expect(store.todayDateKey == DateKey.from(Date(), timeZone: StatsTimeZone.chinaStandard))
        #expect(store.selectedDateKey == store.todayDateKey)

        try store.addQuickWater(300)
        let shanghaiLogs = try store.waterRepo.fetchWaterLogs(dateKey: store.todayDateKey)
        #expect(shanghaiLogs.contains { $0.amountMl == 300 })
        #expect(store.todayWaterMl == shanghaiLogs.reduce(0) { $0 + $1.amountMl })

        await store.updateStatsTimeZone(.followSystem)
        #expect(store.statsTimeZoneOption == .followSystem)
        #expect(store.todayDateKey == DateKey.from(Date(), timeZone: .current))
    }

    @Test("Today workout completion summary and per-template completion indicator distinguish empty, partial, completed, multi-session, and yesterday workouts")
    func testTodayWorkoutCompletionIndicators() throws {
        let db = try AppDatabase.makeInMemory()
        let store = try AppStore(database: db, healthDataSource: NoOpHealthDataSource())
        try store.bootstrapCatalogIfNeeded()

        let tpl = try #require(store.templates.first)
        let plannedSets = tpl.1.reduce(0) { $0 + max(1, $1.defaultSets) }
        #expect(plannedSets > 1)

        // 1. Before any workout today
        #expect(store.todayCompletedWorkoutSummary() == nil)
        #expect(store.todayCompletedSession(for: tpl.0, items: tpl.1) == nil)

        // 2. Empty 0-set workout does not mark today completed
        try store.startWorkout(from: tpl.0, items: tpl.1)
        try store.finishActiveWorkout()
        #expect(store.todayCompletedWorkoutSummary() == nil)
        #expect(store.todayCompletedSession(for: tpl.0, items: tpl.1) == nil)

        // 3. Partial template workout stays partial (not fully completed for the template)
        try store.startWorkout(from: tpl.0, items: tpl.1)
        let partialSessionId = try #require(store.activeSession?.id)
        var firstSet = try #require(store.activeExerciseGroups.first?.sets.first)
        firstSet.weightKg = 50
        firstSet.reps = 10
        firstSet.isCompleted = true
        try store.updateActiveSet(firstSet, triggerRestTimerIfCompleted: false)
        try store.finishActiveWorkout()

        #expect(store.recentPartialProgress(for: tpl.0, items: tpl.1)?.session.id == partialSessionId)
        #expect(store.todayCompletedSession(for: tpl.0, items: tpl.1) == nil)

        // 4. Resume and finish all remaining sets -> template is now marked completed today
        try store.resumeActiveOrLatestPartialWorkout()
        for group in store.activeExerciseGroups {
            for var set in group.sets where !set.isCompleted {
                set.weightKg = 50
                set.reps = 10
                set.isCompleted = true
                try store.updateActiveSet(set, triggerRestTimerIfCompleted: false)
            }
        }
        try store.finishActiveWorkout()

        let completedTplSession = try #require(store.todayCompletedSession(for: tpl.0, items: tpl.1))
        #expect(completedTplSession.id == partialSessionId)
        #expect(store.isSessionToday(completedTplSession) == true)

        let summary1 = try #require(store.todayCompletedWorkoutSummary())
        #expect(summary1.latestSession.id == partialSessionId)
        #expect(summary1.sessionCount == 1)
        #expect(summary1.totalCompletedSets == plannedSets)
        #expect(summary1.totalVolumeKg == Double(plannedSets * 500))

        // 5. Second workout today (blank workout) increments sessionCount and aggregates sets/volume
        try store.startBlankWorkout(title: "晚间加练")
        let exercise = try #require(try store.exerciseRepo.fetchById(tpl.1[0].exerciseId))
        try store.appendExerciseToActiveWorkout(exercise)
        var extraSet = try #require(store.activeExerciseGroups.first?.sets.first)
        extraSet.weightKg = 40
        extraSet.reps = 10
        extraSet.isCompleted = true
        try store.updateActiveSet(extraSet, triggerRestTimerIfCompleted: false)
        let secondSessionId = try #require(store.activeSession?.id)
        try store.finishActiveWorkout()

        let summary2 = try #require(store.todayCompletedWorkoutSummary())
        #expect(summary2.latestSession.id == secondSessionId)
        #expect(summary2.sessionCount == 2)
        #expect(summary2.totalCompletedSets == plannedSets + 1)
        #expect(summary2.totalVolumeKg == Double(plannedSets * 500 + 400))

        // 6. Sessions shifted to yesterday are excluded from today's indicators
        let thirtyHoursMs: Int64 = 30 * 3600 * 1000
        try store.database.write { conn in
            try conn.execute(
                """
                UPDATE workout_sessions
                SET started_at = started_at - ?, ended_at = ended_at - ?, updated_at = updated_at - ?;
                """,
                arguments: [
                    .int64(thirtyHoursMs),
                    .int64(thirtyHoursMs),
                    .int64(thirtyHoursMs),
                ]
            )
        }
        try store.reloadAll()

        #expect(store.todayCompletedWorkoutSummary() == nil)
        #expect(store.todayCompletedSession(for: tpl.0, items: tpl.1) == nil)
        if let oldSession = store.recentCompletedSessions.first {
            #expect(store.isSessionToday(oldSession) == false)
        }
    }
}
