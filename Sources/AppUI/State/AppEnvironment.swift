import Foundation
import Observation
import CoreDomain
import LocalDatabase
import MoveKitCatalog
import HealthBridge
#if canImport(UserNotifications)
import UserNotifications
#endif

public struct ActiveWorkoutExerciseGroup: Identifiable, Sendable, Equatable {
    public let exercise: Exercise
    public var sets: [WorkoutSet]
    public var previousReferenceSets: [WorkoutSet]

    public var id: String { exercise.id }
}

public struct CompletedWorkoutSummary: Identifiable, Sendable, Equatable {
    public let session: WorkoutSession
    public let durationSeconds: Int
    public let workedPrimaryMuscles: Set<MuscleGroup>
    public let workedSecondaryMuscles: Set<MuscleGroup>
    public let completedSetCount: Int

    public var id: String { session.id }
}

public struct TemplatePartialProgress: Equatable, Sendable {
    public let session: WorkoutSession
    public let completedSets: Int
    public let plannedSets: Int

    public var remainingSets: Int { max(0, plannedSets - completedSets) }
}

public struct TodayWorkoutCompletionSummary: Equatable, Sendable {
    public let latestSession: WorkoutSession
    public let sessionCount: Int
    public let totalDurationMinutes: Int
    public let totalCompletedSets: Int
    public let totalVolumeKg: Double
}

@MainActor
@Observable
public final class AppStore {
    public static let moveKitAttributionNotice = "Exercise data by MoveKit (https://movekit.com), licensed under CC BY 4.0."
    public static let muscleMapAttributionNotice = "Anatomical vector muscle map derived from movekit-dev/muscle-map (MIT License)."

    // Core dependencies (rebound atomically on backup restore)
    public private(set) var database: AppDatabase
    public private(set) var exerciseRepo: ExerciseRepository
    public private(set) var workoutRepo: WorkoutRepository
    public private(set) var nutritionRepo: NutritionRepository
    public private(set) var waterRepo: WaterRepository
    public private(set) var healthRepo: HealthMetricsRepository
    public private(set) var profileRepo: UserProfileRepository

    public let healthDataSource: any HealthDataSourceProtocol
    public let mediaProvider: any ExerciseMediaProvider
    public let backupService = BackupService()

    // Published App State
    public private(set) var userProfile: UserProfile
    public private(set) var statsTimeZoneOption: StatsTimeZoneOption
    public private(set) var exerciseCount: Int = 0
    public private(set) var foodCount: Int = 0
    public private(set) var catalogRevision: Int = 0
    public private(set) var muscleMap: MuscleMapGeometry?
    public private(set) var templates: [(WorkoutTemplate, [WorkoutTemplateItem])] = []

    // Selected nutrition date & daily snapshots
    public var selectedDateKey: String = DateKey.from(Date())
    public private(set) var todaySummary: DailyNutritionSummary
    public private(set) var selectedDayMeals: [MealEntry] = []
    public private(set) var selectedDayWaterLogs: [WaterLog] = []
    public private(set) var todayWaterMl: Int = 0
    public private(set) var todayPedometer: DailyPedometerSummary?
    public private(set) var todayExternalActivities: [ExternalActivity] = []
    public private(set) var latestWeightKg: Double?
    public private(set) var previousWeightKg: Double?
    public private(set) var latestSleepLog: SleepLog?

    public var statsTimeZone: TimeZone {
        StatsTimeZone.resolvedTimeZone(option: statsTimeZoneOption)
    }

    public var statsCalendar: Calendar {
        StatsTimeZone.calendar(timeZone: statsTimeZone)
    }

    public var todayDateKey: String {
        DateKey.from(Date(), timeZone: statsTimeZone)
    }

    public var latestBMI: BMIResult? {
        guard let weight = latestWeightKg, let height = userProfile.heightCm else { return nil }
        return BodyMetricsCalculator.bmi(weightKg: weight, heightCm: height)
    }

    public var targetBMI: BMIResult? {
        guard let targetWeight = userProfile.targetWeightKg, let height = userProfile.heightCm else { return nil }
        return BodyMetricsCalculator.bmi(weightKg: targetWeight, heightCm: height)
    }

    // Trends state (7 / 30 / 90 days)
    public var trendsRangeDays: Int = 30
    public private(set) var sevenDayHeatmap: [MuscleGroup: MuscleHeatScore] = [:]
    public private(set) var weightTrendPoints: [WeightTrendPoint] = []
    public private(set) var sleepTrendLogs: [SleepLog] = []
    public private(set) var recentSessions: [WorkoutSession] = []
    public private(set) var currentStreakDays: Int = 0

    // Active Workout Runner State
    public private(set) var activeSession: WorkoutSession?
    public private(set) var activeExerciseGroups: [ActiveWorkoutExerciseGroup] = []
    public private(set) var recentCompletedSessions: [WorkoutSession] = []
    public var isShowingActiveWorkout: Bool = false
    public var lastCompletedSummary: CompletedWorkoutSummary?

    // Rest Timer State (wall-clock backed so backgrounding never drifts)
    public private(set) var restTimerRemainingSec: Int = 0
    public private(set) var restTimerTotalSec: Int = 0
    public private(set) var restTimerEndDate: Date?
    @ObservationIgnored private var restTimerTask: Task<Void, Never>?

    // Per-set action countdown timer (persists across view collapse / 3D detail sheet)
    public let setActionTimer = SetActionTimerController()

    // Health / Activity sync status message
    public var healthSyncStatusText: String = "未同步（点击「同步」读取步数与活动）"
    public var isHealthAuthorized: Bool = false
    public private(set) var isSyncingHealth: Bool = false
    public private(set) var lastHealthSyncAt: Date?
    public private(set) var healthAuthorizationState: HealthAuthorizationState = .notDetermined
    public private(set) var healthSyncDidFail: Bool = false
    public var lastShortcutsImportBanner: String?

    // AI Coach state (synchronized across tabs; API key stays strictly in Keychain)
    public private(set) var aiCoachConfig: AICoachConfiguration
    public private(set) var aiCoachHasAPIKey: Bool

    public var isAICoachEnabled: Bool { aiCoachConfig.isEnabled }
    public var isAICoachReady: Bool { aiCoachConfig.isReady(hasAPIKey: aiCoachHasAPIKey) }

    public var isMotionPermissionDenied: Bool {
        healthAuthorizationState == .denied
    }

    public var lastHealthSyncFormatted: String? {
        guard let lastHealthSyncAt else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: lastHealthSyncAt)
    }

    public init(
        database: AppDatabase,
        healthDataSource: any HealthDataSourceProtocol = NoOpHealthDataSource(),
        mediaProvider: any ExerciseMediaProvider = VectorAnatomyMediaProvider()
    ) throws {
        self.database = database
        self.exerciseRepo = ExerciseRepository(db: database)
        self.workoutRepo = WorkoutRepository(db: database)
        self.nutritionRepo = NutritionRepository(db: database)
        self.waterRepo = WaterRepository(db: database)
        self.healthRepo = HealthMetricsRepository(db: database)
        let pRepo = UserProfileRepository(db: database)
        self.profileRepo = pRepo
        self.healthDataSource = healthDataSource
        self.mediaProvider = mediaProvider
        self.healthAuthorizationState = healthDataSource.authorizationState

        let profile = try pRepo.fetchOrCreateDefault()
        self.userProfile = profile
        let loadedStatsTimeZoneOption = StatsTimeZoneStore.standard.load()
        self.statsTimeZoneOption = loadedStatsTimeZoneOption
        self.selectedDateKey = DateKey.from(
            Date(),
            timeZone: StatsTimeZone.resolvedTimeZone(option: loadedStatsTimeZoneOption)
        )
        self.todaySummary = NutritionCalculator.dailySummary(entries: [], waterLogs: [], profile: profile)
        self.aiCoachConfig = AICoachConfigStore.load()
        self.aiCoachHasAPIKey = !AICoachKeychainStore.loadAPIKey().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        self.setActionTimer.onAutoCompleteSet = { [weak self] completedSetId in
            self?.completeActiveSetById(completedSetId)
        }
    }

    public func updateAICoachConfig(_ config: AICoachConfiguration) {
        aiCoachConfig = config
        AICoachConfigStore.save(config)
    }

    /// Persists the statistics timezone and immediately refreshes daily views without restarting.
    public func updateStatsTimeZone(_ option: StatsTimeZoneOption) async {
        guard option != statsTimeZoneOption else { return }
        StatsTimeZoneStore.standard.save(option)
        statsTimeZoneOption = option
        selectedDateKey = todayDateKey
        try? reloadAll()

        if healthAuthorizationState == .authorized || isHealthAuthorized {
            try? await healthDataSource.syncRecentBodyMetricsAndSleep(days: 7)
        }
        await refreshPedometerIfAvailable()
        try? reloadAll()
    }

    public func updateAICoachAPIKey(_ key: String) {
        AICoachKeychainStore.saveAPIKey(key)
        aiCoachHasAPIKey = !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func refreshAICoachState() {
        aiCoachConfig = AICoachConfigStore.load()
        aiCoachHasAPIKey = !AICoachKeychainStore.loadAPIKey().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func bootstrapCatalogIfNeeded() throws {
        _ = try MoveKitCatalogLoader().seedIfNeeded(into: database)
        try StarterTemplatesSeeder().seedStarterTemplatesIfNeeded(into: database)
        _ = try FoodCatalogSeeder().seedIfNeeded(into: database)
        self.muscleMap = try MuscleMapGeometry.loadBundled()
        try reloadAll()
    }

    public func reloadAll() throws {
        userProfile = try profileRepo.fetchOrCreateDefault()
        exerciseCount = try exerciseRepo.countAll()
        foodCount = try nutritionRepo.countFoods()
        templates = try workoutRepo.fetchTemplates()
        recentCompletedSessions = try workoutRepo.fetchCompletedSessions(limit: 30)
        if activeSession == nil {
            try restoreActiveSessionIfNeeded()
        }

        let todayKey = todayDateKey
        let todayMeals = try nutritionRepo.fetchMealEntries(dateKey: todayKey)
        let todayWaterLogs = try waterRepo.fetchWaterLogs(dateKey: todayKey)
        todayWaterMl = todayWaterLogs.reduce(0) { $0 + $1.amountMl }
        todaySummary = NutritionCalculator.dailySummary(
            entries: todayMeals,
            waterLogs: todayWaterLogs,
            profile: userProfile
        )
        todayExternalActivities = try healthRepo.fetchExternalActivities(dateKey: todayKey)

        selectedDayMeals = try nutritionRepo.fetchMealEntries(dateKey: selectedDateKey)
        selectedDayWaterLogs = try waterRepo.fetchWaterLogs(dateKey: selectedDateKey)

        catalogRevision &+= 1
        try reloadTrends()
    }

    public func reloadTrends() throws {
        let now = Date()
        let timeZone = statsTimeZone
        let todayKey = DateKey.from(now, timeZone: timeZone)
        let cal = StatsTimeZone.calendar(timeZone: timeZone)
        let startDate = cal.date(byAdding: .day, value: -max(6, trendsRangeDays - 1), to: now) ?? now
        let startKey = DateKey.from(startDate, timeZone: timeZone)

        // Chart data scoped to trendsRangeDays
        weightTrendPoints = try healthRepo.fetchWeightTrend(fromDateKey: startKey, toDateKey: todayKey)
        let rawSleepTrend = try healthRepo.fetchSleepLogs(fromDateKey: startKey, toDateKey: todayKey)
        sleepTrendLogs = Self.deduplicateSleepLogsByDateKey(rawSleepTrend)

        // Dashboard latest vitals decoupled from trendsRangeDays (365-day lookback)
        let vitalsStartDate = cal.date(byAdding: .day, value: -365, to: now) ?? now
        let vitalsStartKey = DateKey.from(vitalsStartDate, timeZone: timeZone)
        let allRecentWeights = try healthRepo.fetchWeightTrend(fromDateKey: vitalsStartKey, toDateKey: todayKey)
        latestWeightKg = allRecentWeights.last?.weightKg
        previousWeightKg = allRecentWeights.count >= 2 ? allRecentWeights[allRecentWeights.count - 2].weightKg : nil

        // Compute offline consecutive check-in streak (workout, water, meal, or weight) up to 60 days back.
        let streakStart = cal.date(byAdding: .day, value: -60, to: now) ?? now
        let streakSessions = try workoutRepo.fetchSessions(
            fromMs: Int64(streakStart.timeIntervalSince1970 * 1000),
            toMs: Int64(now.timeIntervalSince1970 * 1000) + 86_400_000
        )
        var activeDays = Set<String>()
        for sess in streakSessions {
            activeDays.insert(DateKey.from(Date(timeIntervalSince1970: Double(sess.startedAt) / 1000.0), timeZone: timeZone))
        }
        for pt in allRecentWeights {
            activeDays.insert(pt.dateKey)
        }
        var streak = 0
        for offset in 0..<60 {
            guard let dayDate = cal.date(byAdding: .day, value: -offset, to: now) else { break }
            let key = DateKey.from(dayDate, timeZone: timeZone)
            let hasActivity = activeDays.contains(key)
                || ((try? waterRepo.fetchWaterLogs(dateKey: key).isEmpty == false) ?? false)
                || ((try? nutritionRepo.fetchMealEntries(dateKey: key).isEmpty == false) ?? false)
            if hasActivity {
                streak += 1
            } else if offset == 0 {
                // Morning grace period: keep yesterday's streak alive until the day is over.
                continue
            } else {
                break
            }
        }
        currentStreakDays = streak

        let allRecentSleep = Self.deduplicateSleepLogsByDateKey(
            try healthRepo.fetchSleepLogs(fromDateKey: vitalsStartKey, toDateKey: todayKey)
        )
        latestSleepLog = allRecentSleep.last

        let sevenDaysAgoMs = Int64((now.addingTimeInterval(-7 * 86400).timeIntervalSince1970 * 1000.0).rounded())
        let completedLast7d = try workoutRepo.fetchCompletedSets(sinceMs: sevenDaysAgoMs)
        sevenDayHeatmap = MuscleHeatmapCalculator.compute7DayScores(sets: completedLast7d)

        let rangeStartMs = Int64((startDate.timeIntervalSince1970 * 1000.0).rounded())
        let nowMs = DateKey.nowUnixMs()
        recentSessions = try workoutRepo.fetchSessions(fromMs: rangeStartMs, toMs: nowMs)
    }

    private static func deduplicateSleepLogsByDateKey(_ logs: [SleepLog]) -> [SleepLog] {
        func sourceRank(_ source: String) -> Int {
            switch source {
            case "healthkit": return 3
            case "shortcuts": return 2
            default: return 1
            }
        }
        var bestByDay: [String: SleepLog] = [:]
        for log in logs {
            if let existing = bestByDay[log.dateKey] {
                let newRank = sourceRank(log.source)
                let oldRank = sourceRank(existing.source)
                if newRank > oldRank || (newRank == oldRank && log.updatedAt >= existing.updatedAt) {
                    bestByDay[log.dateKey] = log
                }
            } else {
                bestByDay[log.dateKey] = log
            }
        }
        return bestByDay.keys.sorted().compactMap { bestByDay[$0] }
    }

    // MARK: - Water Actions (1-Tap)

    public func addQuickWater(_ amountMl: Int, dateKey: String? = nil) throws {
        guard amountMl > 0 else { return }
        let targetDate = dateKey ?? todayDateKey
        let log = try waterRepo.addWater(dateKey: targetDate, amountMl: amountMl, loggedAt: DateKey.nowUnixMs())
        Haptics.light()
        try reloadAll()
        let repo = waterRepo
        let source = healthDataSource
        Task {
            if let hkUuid = try? await source.writeWaterLog(log) {
                try? repo.updateExternalId(id: log.id, externalId: hkUuid)
            }
        }
    }

    public func undoLatestWater(dateKey: String? = nil) throws {
        let targetDate = dateKey ?? todayDateKey
        let undone = try waterRepo.undoLatestWater(dateKey: targetDate, at: DateKey.nowUnixMs())
        Haptics.light()
        try reloadAll()
        if let extId = undone?.externalId, !extId.isEmpty {
            let source = healthDataSource
            Task { await source.deleteHealthSample(kind: .water, externalId: extId) }
        }
    }

    public func deleteWaterLog(id: String) throws {
        let deleted = try waterRepo.softDeleteWater(id: id, at: DateKey.nowUnixMs())
        Haptics.light()
        try reloadAll()
        if let extId = deleted?.externalId, !extId.isEmpty {
            let source = healthDataSource
            Task { await source.deleteHealthSample(kind: .water, externalId: extId) }
        }
    }

    // MARK: - Profile & Onboarding Actions

    public func saveOnboardingTargets(
        sex: BiologicalSex,
        birthYear: Int,
        birthMonth: Int? = nil,
        heightCm: Double,
        currentWeightKg: Double,
        activity: ActivityLevel,
        goal: GoalType,
        logWeight: Bool = true
    ) throws {
        let computedAge = BodyMetricsCalculator.exactAge(birthYear: birthYear, birthMonth: birthMonth)
        let age = max(14, min(100, computedAge))
        let targets = NutritionCalculator.recommendedTargets(
            sex: sex,
            age: age,
            heightCm: heightCm,
            weightKg: currentWeightKg,
            activity: activity,
            goal: goal
        )

        var updated = userProfile
        updated.biologicalSex = sex
        updated.birthYear = birthYear
        updated.birthMonth = birthMonth
        updated.heightCm = heightCm
        updated.activityLevel = activity
        updated.goalType = goal
        updated.dailyKcalTarget = targets.dailyKcal
        updated.proteinTargetG = targets.proteinG
        updated.carbsTargetG = targets.carbsG
        updated.fatTargetG = targets.fatG
        updated.onboardingDismissed = true
        updated.updatedAt = DateKey.nowUnixMs()
        try profileRepo.update(updated)

        if logWeight && currentWeightKg > 0 {
            try logManualWeight(currentWeightKg)
        } else {
            try reloadAll()
        }
    }

    public func dismissOnboarding() throws {
        var updated = userProfile
        updated.onboardingDismissed = true
        updated.updatedAt = DateKey.nowUnixMs()
        try profileRepo.update(updated)
        try reloadAll()
    }

    public func updateProfile(_ profile: UserProfile) throws {
        var updated = profile
        updated.updatedAt = DateKey.nowUnixMs()
        try profileRepo.update(updated)
        try reloadAll()
    }

    // MARK: - Manual Weight & Sleep Actions

    public func logManualWeight(_ weightKg: Double, dateKey: String? = nil) throws {
        guard weightKg > 0 else { return }
        let nowMs = DateKey.nowUnixMs()
        let resolvedDateKey = dateKey ?? todayDateKey
        let metric = try healthRepo.logManualBodyMetric(BodyMetric(
            id: UUID().uuidString,
            dateKey: resolvedDateKey,
            metricType: .weightKg,
            value: weightKg,
            unit: "kg",
            source: "manual",
            externalId: nil,
            createdAt: nowMs,
            updatedAt: nowMs
        ))
        try reloadAll()
        let repo = healthRepo
        let source = healthDataSource
        Task {
            if let hkUuid = try? await source.writeBodyMetric(metric) {
                try? repo.updateBodyMetricExternalId(id: metric.id, externalId: hkUuid)
            }
        }
    }

    public func logManualSleep(totalMinutes: Int, dateKey: String? = nil) throws {
        guard totalMinutes > 0 else { return }
        let nowMs = DateKey.nowUnixMs()
        let startMs = nowMs - Int64(totalMinutes) * 60_000
        let resolvedDateKey = dateKey ?? todayDateKey
        try healthRepo.upsertSleepLog(SleepLog(
            id: UUID().uuidString,
            dateKey: resolvedDateKey,
            startAt: startMs,
            endAt: nowMs,
            totalMinutes: totalMinutes,
            source: "manual",
            externalId: nil,
            createdAt: nowMs,
            updatedAt: nowMs
        ))
        try reloadAll()
    }

    // MARK: - Nutrition Actions

    public func addFoodMeal(food: FoodItem, mealType: MealType, grams: Double, dateKey: String? = nil) throws {
        let ratio = max(0, grams) / 100.0
        let nowMs = DateKey.nowUnixMs()
        _ = try nutritionRepo.addMealEntry(MealEntry(
            id: UUID().uuidString,
            dateKey: dateKey ?? selectedDateKey,
            mealType: mealType,
            foodItemId: food.id,
            foodNameSnapshot: food.name,
            servingGrams: grams,
            kcal: food.kcalPer100g * ratio,
            proteinG: food.proteinG * ratio,
            carbsG: food.carbsG * ratio,
            fatG: food.fatG * ratio,
            createdAt: nowMs,
            updatedAt: nowMs
        ))
        try reloadAll()
    }

    public func addQuickCalorieMeal(
        name: String,
        mealType: MealType,
        kcal: Double,
        proteinG: Double = 0,
        carbsG: Double = 0,
        fatG: Double = 0,
        dateKey: String? = nil
    ) throws {
        let nowMs = DateKey.nowUnixMs()
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "快捷记录" : name
        _ = try nutritionRepo.addMealEntry(MealEntry(
            id: UUID().uuidString,
            dateKey: dateKey ?? selectedDateKey,
            mealType: mealType,
            foodItemId: nil,
            foodNameSnapshot: displayName,
            servingGrams: 1,
            kcal: max(0, kcal),
            proteinG: max(0, proteinG),
            carbsG: max(0, carbsG),
            fatG: max(0, fatG),
            createdAt: nowMs,
            updatedAt: nowMs
        ))
        try reloadAll()
    }

    @discardableResult
    public func copyPreviousDayMeal(mealType: MealType, toDateKey: String? = nil) throws -> Int {
        let targetKey = toDateKey ?? selectedDateKey
        let prevKey = Self.previousDateKey(before: targetKey)
        let cloned = try nutritionRepo.copyMealGroup(
            fromDateKey: prevKey,
            mealType: mealType,
            toDateKey: targetKey,
            nowMs: DateKey.nowUnixMs()
        )
        try reloadAll()
        return cloned.count
    }

    public func deleteMealEntry(id: String) throws {
        try nutritionRepo.softDeleteMealEntry(id: id, at: DateKey.nowUnixMs())
        try reloadAll()
    }

    // MARK: - Active Workout Runner Actions

    public func startBlankWorkout(title: String = "自由训练") throws {
        setActionTimer.stopAndReset()
        let session = try workoutRepo.startSession(title: title, templateId: nil, startedAt: DateKey.nowUnixMs())
        activeSession = session
        activeExerciseGroups = []
        isShowingActiveWorkout = true
    }

    public func startWorkout(from template: WorkoutTemplate, items: [WorkoutTemplateItem]) throws {
        setActionTimer.stopAndReset()
        let nowMs = DateKey.nowUnixMs()
        let session = try workoutRepo.startSession(title: template.name, templateId: template.id, startedAt: nowMs)
        var groups: [ActiveWorkoutExerciseGroup] = []

        for (groupIdx, item) in items.enumerated() {
            guard let exercise = try exerciseRepo.fetchById(item.exerciseId) else { continue }
            let previous = try workoutRepo.fetchLastPerformedSets(
                forExerciseId: exercise.id,
                excludingSessionId: session.id
            )
            var sets: [WorkoutSet] = []
            for setIdx in 0..<max(1, item.defaultSets) {
                let prevRef = setIdx < previous.count ? previous[setIdx] : previous.last
                let isRepBased = (exercise.trackingType == .weightedReps || exercise.trackingType == .bodyweightReps)
                let defaultRepsValue = isRepBased ? (prevRef?.reps ?? item.defaultReps) : nil
                let defaultDurationValue = (exercise.trackingType == .duration)
                    ? (prevRef?.durationSec ?? 60)
                    : prevRef?.durationSec
                let set = WorkoutSet(
                    id: UUID().uuidString,
                    sessionId: session.id,
                    exerciseId: exercise.id,
                    orderIndex: groupIdx,
                    setNumber: setIdx + 1,
                    setType: .working,
                    weightKg: isRepBased ? prevRef?.weightKg : nil,
                    reps: defaultRepsValue,
                    durationSec: defaultDurationValue,
                    distanceM: exercise.trackingType == .cardio ? prevRef?.distanceM : nil,
                    isCompleted: false,
                    createdAt: nowMs,
                    updatedAt: nowMs
                )
                try workoutRepo.addOrUpdateSet(set)
                sets.append(set)
            }
            groups.append(ActiveWorkoutExerciseGroup(
                exercise: exercise,
                sets: sets,
                previousReferenceSets: previous
            ))
        }

        activeSession = session
        activeExerciseGroups = groups
        isShowingActiveWorkout = true
    }

    public func appendExerciseToActiveWorkout(_ exercise: Exercise) throws {
        guard let session = activeSession else { return }
        if activeExerciseGroups.contains(where: { $0.exercise.id == exercise.id }) { return }
        let nowMs = DateKey.nowUnixMs()
        let previous = try workoutRepo.fetchLastPerformedSets(
            forExerciseId: exercise.id,
            excludingSessionId: session.id
        )
        let orderIdx = activeExerciseGroups.count
        let firstSet = WorkoutSet(
            id: UUID().uuidString,
            sessionId: session.id,
            exerciseId: exercise.id,
            orderIndex: orderIdx,
            setNumber: 1,
            setType: .working,
            weightKg: previous.first?.weightKg,
            reps: previous.first?.reps ?? (exercise.trackingType == .weightedReps || exercise.trackingType == .bodyweightReps ? 10 : nil),
            durationSec: previous.first?.durationSec ?? (exercise.trackingType == .duration ? 60 : nil),
            distanceM: previous.first?.distanceM,
            isCompleted: false,
            createdAt: nowMs,
            updatedAt: nowMs
        )
        try workoutRepo.addOrUpdateSet(firstSet)
        activeExerciseGroups.append(ActiveWorkoutExerciseGroup(
            exercise: exercise,
            sets: [firstSet],
            previousReferenceSets: previous
        ))
    }

    public func addSetToActiveExercise(exerciseId: String) throws {
        guard let session = activeSession,
              let gIdx = activeExerciseGroups.firstIndex(where: { $0.exercise.id == exerciseId }) else { return }
        let nowMs = DateKey.nowUnixMs()
        let existing = activeExerciseGroups[gIdx].sets
        let last = existing.last
        let newSet = WorkoutSet(
            id: UUID().uuidString,
            sessionId: session.id,
            exerciseId: exerciseId,
            orderIndex: gIdx,
            setNumber: existing.count + 1,
            setType: .working,
            weightKg: last?.weightKg,
            reps: last?.reps,
            durationSec: last?.durationSec,
            distanceM: last?.distanceM,
            isCompleted: false,
            createdAt: nowMs,
            updatedAt: nowMs
        )
        try workoutRepo.addOrUpdateSet(newSet)
        activeExerciseGroups[gIdx].sets.append(newSet)
    }

    public func updateActiveSet(_ updatedSet: WorkoutSet, triggerRestTimerIfCompleted: Bool = true) throws {
        guard let gIdx = activeExerciseGroups.firstIndex(where: { $0.exercise.id == updatedSet.exerciseId }),
              let sIdx = activeExerciseGroups[gIdx].sets.firstIndex(where: { $0.id == updatedSet.id }) else {
            return
        }
        let wasCompleted = activeExerciseGroups[gIdx].sets[sIdx].isCompleted
        var copy = updatedSet
        copy.updatedAt = DateKey.nowUnixMs()
        let saved = try workoutRepo.addOrUpdateSet(copy)
        activeExerciseGroups[gIdx].sets[sIdx] = saved

        if !wasCompleted && saved.isCompleted {
            Haptics.light()
            if triggerRestTimerIfCompleted {
                startRestTimer(seconds: userProfile.defaultRestSec)
            }
        }
    }

    public func updateExerciseWeight(exerciseId: String, weightKg: Double?) throws {
        guard let gIdx = activeExerciseGroups.firstIndex(where: { $0.exercise.id == exerciseId }) else { return }
        let nowMs = DateKey.nowUnixMs()
        for sIdx in activeExerciseGroups[gIdx].sets.indices {
            var copy = activeExerciseGroups[gIdx].sets[sIdx]
            copy.weightKg = weightKg
            copy.updatedAt = nowMs
            let saved = try workoutRepo.addOrUpdateSet(copy)
            activeExerciseGroups[gIdx].sets[sIdx] = saved
        }
    }

    public func removeActiveSet(exerciseId: String, setId: String) throws {
        guard let gIdx = activeExerciseGroups.firstIndex(where: { $0.exercise.id == exerciseId }) else { return }
        try workoutRepo.softDeleteSet(id: setId, at: DateKey.nowUnixMs())
        activeExerciseGroups[gIdx].sets.removeAll { $0.id == setId }
    }

    public func completeActiveSetById(_ setId: String) {
        for group in activeExerciseGroups {
            if var target = group.sets.first(where: { $0.id == setId }) {
                if !target.isCompleted {
                    target.isCompleted = true
                    try? updateActiveSet(target, triggerRestTimerIfCompleted: false)
                }
                return
            }
        }
    }

    public func finishActiveWorkout(notes: String? = nil) throws {
        guard let session = activeSession else { return }
        skipRestTimer()
        setActionTimer.stopAndReset()
        let endedAt = DateKey.nowUnixMs()
        try workoutRepo.softDeleteIncompleteSets(sessionId: session.id, at: endedAt)
        let completed = try workoutRepo.completeSession(id: session.id, endedAt: endedAt, notes: notes)

        var primary: Set<MuscleGroup> = []
        var secondary: Set<MuscleGroup> = []
        var completedCount = 0
        for group in activeExerciseGroups {
            let doneSets = group.sets.filter { $0.isCompleted && $0.setType != .warmup }
            if !doneSets.isEmpty {
                completedCount += doneSets.count
                primary.formUnion(group.exercise.primaryMuscles)
                secondary.formUnion(group.exercise.secondaryMuscles)
            }
        }
        secondary.subtract(primary)

        let durationSec = max(1, Int((endedAt - session.startedAt) / 1000))
        lastCompletedSummary = CompletedWorkoutSummary(
            session: completed,
            durationSeconds: durationSec,
            workedPrimaryMuscles: primary,
            workedSecondaryMuscles: secondary,
            completedSetCount: completedCount
        )

        activeSession = nil
        activeExerciseGroups = []
        isShowingActiveWorkout = false
        Haptics.success()
        try reloadAll()

        let repo = workoutRepo
        let source = healthDataSource
        Task {
            if let hkUuid = try? await source.writeWorkoutSession(completed) {
                try? repo.updateSessionExternalId(id: completed.id, externalId: hkUuid)
            }
        }
    }

    public func discardActiveWorkout() throws {
        guard let session = activeSession else { return }
        skipRestTimer()
        setActionTimer.stopAndReset()
        try workoutRepo.discardSession(id: session.id, at: DateKey.nowUnixMs())
        activeSession = nil
        activeExerciseGroups = []
        isShowingActiveWorkout = false
        Haptics.light()
        try reloadAll()
    }

    public func fetchSessionDetail(sessionId: String) -> [ActiveWorkoutExerciseGroup] {
        (try? buildExerciseGroups(forSessionId: sessionId)) ?? []
    }

    public func reopenWorkoutSession(_ session: WorkoutSession) throws {
        guard activeSession == nil else { return }
        setActionTimer.stopAndReset()
        let reopened = try workoutRepo.reopenSession(id: session.id, at: DateKey.nowUnixMs())
        let groups = try buildExerciseGroups(forSessionId: reopened.id)
        activeSession = reopened
        activeExerciseGroups = groups
        isShowingActiveWorkout = true
        try reloadAll()
    }

    /// Returns progress if this template has a recent (today or within 12h) partially completed session.
    public func recentPartialProgress(
        for template: WorkoutTemplate,
        items: [WorkoutTemplateItem],
        now: Date = Date()
    ) -> TemplatePartialProgress? {
        let plannedSets = items.reduce(0) { $0 + max(1, $1.defaultSets) }
        guard plannedSets > 0 else { return nil }

        let todayKey = DateKey.from(now, timeZone: statsTimeZone)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        let twelveHoursMs: Int64 = 12 * 3600 * 1000

        guard let latest = recentCompletedSessions.first(where: { session in
            guard session.templateId == template.id else { return false }
            let startDate = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
            let isToday = DateKey.from(startDate, timeZone: statsTimeZone) == todayKey
            let referenceMs = session.endedAt ?? session.startedAt
            let isWithin12h = (nowMs - referenceMs) >= 0 && (nowMs - referenceMs) <= twelveHoursMs
            return isToday || isWithin12h
        }) else {
            return nil
        }

        guard let savedSets = try? workoutRepo.fetchSessionSets(sessionId: latest.id) else {
            return nil
        }

        var completedByExercise: [String: Int] = [:]
        for set in savedSets where set.isCompleted {
            completedByExercise[set.exerciseId, default: 0] += 1
        }

        var matchedCompleted = 0
        for item in items {
            let target = max(1, item.defaultSets)
            matchedCompleted += min(target, completedByExercise[item.exerciseId, default: 0])
        }

        guard matchedCompleted > 0 && matchedCompleted < plannedSets else {
            return nil
        }

        return TemplatePartialProgress(
            session: latest,
            completedSets: matchedCompleted,
            plannedSets: plannedSets
        )
    }

    /// Returns the most recent partially completed template progress across all templates.
    public func latestPartialProgress(
        now: Date = Date()
    ) -> (template: WorkoutTemplate, items: [WorkoutTemplateItem], progress: TemplatePartialProgress)? {
        var best: (template: WorkoutTemplate, items: [WorkoutTemplateItem], progress: TemplatePartialProgress)?
        for (template, items) in templates {
            guard let progress = recentPartialProgress(for: template, items: items, now: now) else { continue }
            let refMs = progress.session.endedAt ?? progress.session.startedAt
            if let currentBest = best {
                let bestRefMs = currentBest.progress.session.endedAt ?? currentBest.progress.session.startedAt
                if refMs > bestRefMs {
                    best = (template, items, progress)
                }
            } else {
                best = (template, items, progress)
            }
        }
        return best
    }

    /// Resumes the current workout or the most recent partial template progress.
    /// If an active session has 0 completed sets while the same template has a recent partial session,
    /// discards the empty duplicate and resumes the partial session instead.
    public func resumeActiveOrLatestPartialWorkout(now: Date = Date()) throws {
        if let active = activeSession {
            let hasCompletedSets = activeExerciseGroups.contains { group in
                group.sets.contains(where: \.isCompleted)
            }
            if !hasCompletedSets,
               let templateId = active.templateId,
               let match = templates.first(where: { $0.0.id == templateId }),
               let partial = recentPartialProgress(for: match.0, items: match.1, now: now) {
                try discardActiveWorkout()
                try resumePartialTemplateWorkout(
                    session: partial.session,
                    template: match.0,
                    items: match.1
                )
                return
            }
            isShowingActiveWorkout = true
            return
        }

        if let latest = latestPartialProgress(now: now) {
            try resumePartialTemplateWorkout(
                session: latest.progress.session,
                template: latest.template,
                items: latest.items
            )
        }
    }

    /// Reopens a partially completed template session, preserving completed sets and restoring remaining unfinished template sets.
    public func resumePartialTemplateWorkout(
        session: WorkoutSession,
        template: WorkoutTemplate,
        items: [WorkoutTemplateItem]
    ) throws {
        guard activeSession == nil else { return }
        setActionTimer.stopAndReset()
        let nowMs = DateKey.nowUnixMs()
        let reopened = try workoutRepo.reopenSession(id: session.id, at: nowMs)
        let existingSets = try workoutRepo.fetchSessionSets(sessionId: reopened.id)

        var existingByExercise: [String: [WorkoutSet]] = [:]
        var extraExerciseOrder: [String] = []
        let templateExerciseIds = Set(items.map(\.exerciseId))
        for set in existingSets {
            existingByExercise[set.exerciseId, default: []].append(set)
            if !templateExerciseIds.contains(set.exerciseId) && !extraExerciseOrder.contains(set.exerciseId) {
                extraExerciseOrder.append(set.exerciseId)
            }
        }

        var groups: [ActiveWorkoutExerciseGroup] = []
        for (groupIdx, item) in items.enumerated() {
            guard let exercise = try exerciseRepo.fetchById(item.exerciseId) else { continue }
            let previous = try workoutRepo.fetchLastPerformedSets(
                forExerciseId: exercise.id,
                excludingSessionId: reopened.id
            )
            var sets = existingByExercise[exercise.id] ?? []
            let targetCount = max(1, item.defaultSets)

            if sets.count < targetCount {
                let isRepBased = (exercise.trackingType == .weightedReps || exercise.trackingType == .bodyweightReps)
                for setIdx in sets.count..<targetCount {
                    let prevRef = sets.last ?? (setIdx < previous.count ? previous[setIdx] : previous.last)
                    let defaultRepsValue = isRepBased ? (prevRef?.reps ?? item.defaultReps) : nil
                    let defaultDurationValue = (exercise.trackingType == .duration)
                        ? (prevRef?.durationSec ?? 60)
                        : prevRef?.durationSec
                    let newSet = WorkoutSet(
                        id: UUID().uuidString,
                        sessionId: reopened.id,
                        exerciseId: exercise.id,
                        orderIndex: groupIdx,
                        setNumber: setIdx + 1,
                        setType: .working,
                        weightKg: isRepBased ? prevRef?.weightKg : nil,
                        reps: defaultRepsValue,
                        durationSec: defaultDurationValue,
                        distanceM: exercise.trackingType == .cardio ? prevRef?.distanceM : nil,
                        isCompleted: false,
                        createdAt: nowMs,
                        updatedAt: nowMs
                    )
                    try workoutRepo.addOrUpdateSet(newSet)
                    sets.append(newSet)
                }
            }

            groups.append(ActiveWorkoutExerciseGroup(
                exercise: exercise,
                sets: sets,
                previousReferenceSets: previous
            ))
        }

        for exId in extraExerciseOrder {
            guard let exercise = try exerciseRepo.fetchById(exId),
                  let sets = existingByExercise[exId] else { continue }
            let previous = try workoutRepo.fetchLastPerformedSets(
                forExerciseId: exercise.id,
                excludingSessionId: reopened.id
            )
            groups.append(ActiveWorkoutExerciseGroup(
                exercise: exercise,
                sets: sets,
                previousReferenceSets: previous
            ))
        }

        activeSession = reopened
        activeExerciseGroups = groups
        isShowingActiveWorkout = true
        try reloadAll()
    }

    public func deleteWorkoutSession(id: String) throws {
        try workoutRepo.discardSession(id: id, at: DateKey.nowUnixMs())
        try reloadAll()
    }

    /// Returns whether the given workout session started on the current day in `statsTimeZone`.
    public func isSessionToday(_ session: WorkoutSession, now: Date = Date()) -> Bool {
        let todayKey = DateKey.from(now, timeZone: statsTimeZone)
        let startDate = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
        return DateKey.from(startDate, timeZone: statsTimeZone) == todayKey
    }

    /// Returns today's completed workout summary (sessions with at least 1 completed set), or nil if none.
    public func todayCompletedWorkoutSummary(now: Date = Date()) -> TodayWorkoutCompletionSummary? {
        var qualifyingSessions: [(session: WorkoutSession, completedSets: Int)] = []

        for session in recentCompletedSessions where isSessionToday(session, now: now) {
            guard let savedSets = try? workoutRepo.fetchSessionSets(sessionId: session.id) else {
                continue
            }
            let completedCount = savedSets.filter(\.isCompleted).count
            guard completedCount > 0 else { continue }
            qualifyingSessions.append((session, completedCount))
        }

        guard let first = qualifyingSessions.first else { return nil }

        let totalDurationMinutes = qualifyingSessions.reduce(0) { acc, entry in
            if let ended = entry.session.endedAt {
                return acc + max(1, Int((ended - entry.session.startedAt) / 60_000))
            }
            return acc + 1
        }
        let totalCompletedSets = qualifyingSessions.reduce(0) { $0 + $1.completedSets }
        let totalVolumeKg = qualifyingSessions.reduce(0.0) { $0 + $1.session.totalVolumeKg }

        return TodayWorkoutCompletionSummary(
            latestSession: first.session,
            sessionCount: qualifyingSessions.count,
            totalDurationMinutes: totalDurationMinutes,
            totalCompletedSets: totalCompletedSets,
            totalVolumeKg: totalVolumeKg
        )
    }

    /// Returns today's completed session for a template if it is fully done today (not partial and >= 1 completed set).
    public func todayCompletedSession(
        for template: WorkoutTemplate,
        items: [WorkoutTemplateItem],
        now: Date = Date()
    ) -> WorkoutSession? {
        if recentPartialProgress(for: template, items: items, now: now) != nil {
            return nil
        }

        guard let latest = recentCompletedSessions.first(where: { session in
            session.templateId == template.id && isSessionToday(session, now: now)
        }) else {
            return nil
        }

        guard let savedSets = try? workoutRepo.fetchSessionSets(sessionId: latest.id),
              savedSets.contains(where: \.isCompleted) else {
            return nil
        }

        return latest
    }

    private func restoreActiveSessionIfNeeded() throws {
        guard let session = try workoutRepo.fetchActiveSession() else { return }
        let groups = try buildExerciseGroups(forSessionId: session.id)
        activeSession = session
        activeExerciseGroups = groups
    }

    private func buildExerciseGroups(forSessionId sessionId: String) throws -> [ActiveWorkoutExerciseGroup] {
        let allSets = try workoutRepo.fetchSessionSets(sessionId: sessionId)
        var groupedSets: [String: [WorkoutSet]] = [:]
        var exerciseOrder: [String] = []
        for set in allSets {
            if groupedSets[set.exerciseId] == nil {
                exerciseOrder.append(set.exerciseId)
            }
            groupedSets[set.exerciseId, default: []].append(set)
        }
        var groups: [ActiveWorkoutExerciseGroup] = []
        for exId in exerciseOrder {
            guard let exercise = try exerciseRepo.fetchById(exId),
                  let sets = groupedSets[exId] else { continue }
            let previous = try workoutRepo.fetchLastPerformedSets(
                forExerciseId: exercise.id,
                excludingSessionId: sessionId
            )
            groups.append(ActiveWorkoutExerciseGroup(
                exercise: exercise,
                sets: sets,
                previousReferenceSets: previous
            ))
        }
        return groups
    }

    // MARK: - Rest Timer (Wall-Clock Backed)

    public func startRestTimer(seconds: Int) {
        let duration = max(5, seconds)
        restTimerTask?.cancel()
        restTimerTotalSec = duration
        let endDate = Date().addingTimeInterval(TimeInterval(duration))
        restTimerEndDate = endDate
        restTimerRemainingSec = duration
        scheduleRestCompletionNotification(afterSeconds: duration)

        restTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { break }
                let remaining = self.computeWallClockRemaining()
                if remaining > 0 {
                    self.restTimerRemainingSec = remaining
                } else {
                    self.restTimerRemainingSec = 0
                    self.restTimerEndDate = nil
                    Haptics.success()
                    break
                }
            }
        }
    }

    public func refreshRestTimerFromClock() {
        guard restTimerEndDate != nil else { return }
        let remaining = computeWallClockRemaining()
        restTimerRemainingSec = remaining
        if remaining == 0 {
            restTimerTask?.cancel()
            restTimerTask = nil
            restTimerEndDate = nil
        }
    }

    private func computeWallClockRemaining() -> Int {
        guard let endDate = restTimerEndDate else { return 0 }
        return max(0, Int(ceil(endDate.timeIntervalSinceNow)))
    }

    public func adjustRestTimer(delta: Int) {
        let current = restTimerEndDate != nil ? computeWallClockRemaining() : restTimerRemainingSec
        let next = max(0, current + delta)
        if next == 0 {
            skipRestTimer()
        } else {
            startRestTimer(seconds: next)
        }
    }

    public func skipRestTimer() {
        restTimerTask?.cancel()
        restTimerTask = nil
        restTimerEndDate = nil
        restTimerRemainingSec = 0
        restTimerTotalSec = 0
        cancelRestCompletionNotification()
    }

    // MARK: - Health, CoreMotion & Shortcuts Integration

    public func connectAndSyncHealthKit() async {
        guard !isSyncingHealth else { return }
        isSyncingHealth = true
        healthSyncDidFail = false
        defer { isSyncingHealth = false }

        do {
            let granted = try await healthDataSource.requestAuthorization()
            let authState = healthDataSource.authorizationState
            healthAuthorizationState = authState
            isHealthAuthorized = granted || authState == .authorized

            if authState == .denied {
                healthSyncDidFail = true
                healthSyncStatusText = "「运动与健身」权限已拒绝，请前往系统设置开启"
                Haptics.light()
                return
            }

            if authState == .unavailable {
                healthSyncDidFail = false
                healthSyncStatusText = "当前设备无运动协处理器（真机可用，也可通过快捷指令同步）"
                Haptics.light()
                return
            }

            if granted {
                try await healthDataSource.syncRecentBodyMetricsAndSleep(days: 30)
                todayPedometer = await healthDataSource.fetchTodayPedometerSummary()
                lastHealthSyncAt = Date()
                healthSyncDidFail = false
                healthSyncStatusText = "同步成功"
                try reloadAll()
                Haptics.success()
            } else {
                todayPedometer = await healthDataSource.fetchTodayPedometerSummary()
                healthSyncDidFail = true
                healthSyncStatusText = "未授予权限，暂无法读取运动数据"
                Haptics.light()
            }
        } catch {
            healthAuthorizationState = healthDataSource.authorizationState
            healthSyncDidFail = true
            healthSyncStatusText = "同步失败：\(error.localizedDescription)"
            Haptics.light()
        }
    }

    public func refreshPedometerIfAvailable() async {
        healthAuthorizationState = healthDataSource.authorizationState
        if healthAuthorizationState == .denied {
            healthSyncDidFail = true
            healthSyncStatusText = "「运动与健身」权限已拒绝，请前往系统设置开启"
            return
        }
        if let summary = await healthDataSource.fetchTodayPedometerSummary() {
            todayPedometer = summary
            isHealthAuthorized = true
            healthSyncDidFail = false
            if lastHealthSyncAt == nil {
                lastHealthSyncAt = Date()
                healthSyncStatusText = "已自动更新步数"
            }
        }
    }

    @discardableResult
    public func handleIncomingURL(_ url: URL) -> ShortcutsSyncResult? {
        do {
            let batch = try ShortcutsSyncParser.parse(url: url, timeZone: statsTimeZone)
            let result = try ShortcutsSyncParser.apply(batch, to: healthRepo)
            try reloadAll()
            lastShortcutsImportBanner = result.zhSummary
            healthSyncStatusText = result.zhSummary
            Haptics.success()
            return result
        } catch {
            lastShortcutsImportBanner = "快捷指令数据格式无效，请检查参数"
            return nil
        }
    }

    @discardableResult
    public func importShortcutsText(_ text: String) throws -> ShortcutsSyncResult {
        let batch = try ShortcutsSyncParser.parseText(text, timeZone: statsTimeZone)
        let result = try ShortcutsSyncParser.apply(batch, to: healthRepo)
        try reloadAll()
        lastShortcutsImportBanner = result.zhSummary
        healthSyncStatusText = result.zhSummary
        Haptics.success()
        return result
    }

    // MARK: - Backup & Atomic Restore

    public func exportSQLiteBackup(to url: URL) throws {
        try backupService.exportSQLiteBackup(from: database, to: url)
    }

    public func exportJSONArchive() throws -> Data {
        try backupService.exportJSONArchive(from: database)
    }

    public func restoreBackup(from url: URL) throws {
        // Validate & swap BEFORE touching in-memory active workout state so a corrupt file never wipes ongoing workout
        let reopened = try backupService.restoreSQLiteBackup(from: url, replacing: database)

        skipRestTimer()
        activeSession = nil
        activeExerciseGroups = []
        isShowingActiveWorkout = false
        lastCompletedSummary = nil

        self.database = reopened
        self.exerciseRepo = ExerciseRepository(db: reopened)
        self.workoutRepo = WorkoutRepository(db: reopened)
        self.nutritionRepo = NutritionRepository(db: reopened)
        self.waterRepo = WaterRepository(db: reopened)
        self.healthRepo = HealthMetricsRepository(db: reopened)
        self.profileRepo = UserProfileRepository(db: reopened)

        if let rebindable = healthDataSource as? any HealthDataSourceDatabaseRebindable {
            rebindable.rebind(database: reopened)
        }
        try reloadAll()
    }

    // MARK: - Helpers

    private func scheduleRestCompletionNotification(afterSeconds seconds: Int) {
        #if os(iOS) && canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            center.removePendingNotificationRequests(withIdentifiers: ["pulselog.rest.timer"])
            let content = UNMutableNotificationContent()
            content.title = "组间休息结束"
            content.body = "准备好开始下一组训练！"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
            let req = UNNotificationRequest(identifier: "pulselog.rest.timer", content: content, trigger: trigger)
            center.add(req)
        }
        #endif
    }

    private func cancelRestCompletionNotification() {
        #if os(iOS) && canImport(UserNotifications)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["pulselog.rest.timer"])
        #endif
    }

    public static func previousDateKey(before dateKey: String) -> String {
        let parts = dateKey.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return dateKey
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        guard let date = cal.date(from: comps),
              let prev = cal.date(byAdding: .day, value: -1, to: date) else {
            return dateKey
        }
        return DateKey.from(prev, timeZone: cal.timeZone)
    }

    public static func nextDateKey(after dateKey: String) -> String {
        let parts = dateKey.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return dateKey
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d
        guard let date = cal.date(from: comps),
              let next = cal.date(byAdding: .day, value: 1, to: date) else {
            return dateKey
        }
        return DateKey.from(next, timeZone: cal.timeZone)
    }
}
