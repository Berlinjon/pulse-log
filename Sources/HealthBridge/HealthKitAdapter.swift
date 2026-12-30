import Foundation
import CoreDomain
import LocalDatabase

/// Implemented by health adapters backed by `AppDatabase` so backup restores can rebind cleanly.
public protocol HealthDataSourceDatabaseRebindable: AnyObject {
    func rebind(database: AppDatabase)
}

/// Safe fallback used in unit tests, macOS builds, or devices where Apple Health is unavailable.
public struct NoOpHealthDataSource: HealthDataSourceProtocol, Sendable {
    public init() {}

    public func requestAuthorization() async throws -> Bool { false }
    public func syncRecentBodyMetricsAndSleep(days: Int) async throws {}
    public func writeWorkoutSession(_ session: WorkoutSession) async throws -> String? { nil }
    public func writeWaterLog(_ log: WaterLog) async throws -> String? { nil }
    public func writeBodyMetric(_ metric: BodyMetric) async throws -> String? { nil }
    public func deleteHealthSample(kind: HealthSampleKind, externalId: String) async {}
}

#if canImport(HealthKit) && os(iOS)
import HealthKit

public final class HealthKitAdapter: HealthDataSourceProtocol, HealthDataSourceDatabaseRebindable, @unchecked Sendable {
    private let store: HKHealthStore
    private let repoLock = NSLock()
    private var _healthRepo: HealthMetricsRepository
    private let ownBundleId: String

    public var providerDisplayName: String { "Apple Health 直连" }

    public var authorizationState: HealthAuthorizationState {
        HKHealthStore.isHealthDataAvailable() ? .notDetermined : .unavailable
    }

    public static var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    public init(
        database: AppDatabase,
        store: HKHealthStore = HKHealthStore(),
        ownBundleId: String = Bundle.main.bundleIdentifier ?? "com.pulselog.app"
    ) {
        self.store = store
        self._healthRepo = HealthMetricsRepository(db: database)
        self.ownBundleId = ownBundleId
    }

    public func rebind(database: AppDatabase) {
        repoLock.lock()
        _healthRepo = HealthMetricsRepository(db: database)
        repoLock.unlock()
    }

    private var healthRepo: HealthMetricsRepository {
        repoLock.lock()
        defer { repoLock.unlock() }
        return _healthRepo
    }

    public func requestAuthorization() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }

        let readTypes = Self.readObjectTypes()
        let shareTypes = Self.shareSampleTypes()

        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            return true
        } catch {
            // Graceful denial / cancellation: never block or crash local usage
            return false
        }
    }

    public func syncRecentBodyMetricsAndSleep(days: Int = 30) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        let endDate = Date()
        let timeZone = StatsTimeZone.resolvedTimeZone()
        let startDate = StatsTimeZone.date(byAdding: .day, value: -max(1, days), to: endDate, timeZone: timeZone) ?? endDate.addingTimeInterval(-30 * 86400)
        let nowMs = DateKey.nowUnixMs()

        try await syncQuantitySamples(
            identifier: .bodyMass,
            unit: .gramUnit(with: .kilo),
            metricType: .weightKg,
            unitLabel: "kg",
            startDate: startDate,
            endDate: endDate,
            nowMs: nowMs,
            timeZone: timeZone
        )
        try await syncQuantitySamples(
            identifier: .bodyFatPercentage,
            unit: .percent(),
            metricType: .bodyFatPercent,
            unitLabel: "%",
            multiplier: 100.0,
            startDate: startDate,
            endDate: endDate,
            nowMs: nowMs,
            timeZone: timeZone
        )
        try await syncSleepSamples(startDate: startDate, endDate: endDate, nowMs: nowMs, timeZone: timeZone)
        try await syncExternalWorkouts(startDate: startDate, endDate: endDate, nowMs: nowMs, timeZone: timeZone)
    }

    public func writeWorkoutSession(_ session: WorkoutSession) async throws -> String? {
        guard HKHealthStore.isHealthDataAvailable(),
              let endedAt = session.endedAt,
              endedAt > session.startedAt else {
            return nil
        }
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            return nil
        }

        let start = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
        let end = Date(timeIntervalSince1970: Double(endedAt) / 1000.0)
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        if let kcal = session.estimatedKcal, kcal > 0,
           let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
            let energySample = HKCumulativeQuantitySample(
                type: energyType,
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double(kcal)),
                start: start,
                end: end
            )
            try await builder.addSamples([energySample])
        }
        try await builder.endCollection(at: end)
        let workout = try await builder.finishWorkout()
        return workout?.uuid.uuidString
    }

    public func writeWaterLog(_ log: WaterLog) async throws -> String? {
        guard HKHealthStore.isHealthDataAvailable(),
              log.amountMl > 0,
              let waterType = HKQuantityType.quantityType(forIdentifier: .dietaryWater),
              store.authorizationStatus(for: waterType) == .sharingAuthorized else {
            return nil
        }
        let date = Date(timeIntervalSince1970: Double(log.loggedAt) / 1000.0)
        let sample = HKQuantitySample(
            type: waterType,
            quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: Double(log.amountMl)),
            start: date,
            end: date
        )
        try await store.save(sample)
        return sample.uuid.uuidString
    }

    public func writeBodyMetric(_ metric: BodyMetric) async throws -> String? {
        guard HKHealthStore.isHealthDataAvailable(),
              metric.metricType == .weightKg,
              metric.value > 0,
              let massType = HKQuantityType.quantityType(forIdentifier: .bodyMass),
              store.authorizationStatus(for: massType) == .sharingAuthorized else {
            return nil
        }
        let date = Date(timeIntervalSince1970: Double(metric.createdAt) / 1000.0)
        let sample = HKQuantitySample(
            type: massType,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: metric.value),
            start: date,
            end: date
        )
        try await store.save(sample)
        return sample.uuid.uuidString
    }

    public func deleteHealthSample(kind: HealthSampleKind, externalId: String) async {
        guard HKHealthStore.isHealthDataAvailable(),
              let uuid = UUID(uuidString: externalId) else {
            return
        }
        let sampleType: HKSampleType?
        switch kind {
        case .workout: sampleType = HKObjectType.workoutType()
        case .water: sampleType = HKQuantityType.quantityType(forIdentifier: .dietaryWater)
        case .weight: sampleType = HKQuantityType.quantityType(forIdentifier: .bodyMass)
        }
        guard let sampleType,
              store.authorizationStatus(for: sampleType) == .sharingAuthorized else {
            return
        }
        let predicate = HKQuery.predicateForObject(with: uuid)
        _ = try? await store.deleteObjects(of: sampleType, predicate: predicate)
    }

    // MARK: - Private Query Helpers

    private func syncQuantitySamples(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        metricType: BodyMetricType,
        unitLabel: String,
        multiplier: Double = 1.0,
        startDate: Date,
        endDate: Date,
        nowMs: Int64,
        timeZone: TimeZone
    ) async throws {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return }
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let samples: [HKQuantitySample] = (try? await fetchSamples(type: quantityType, predicate: predicate)) ?? []
        let repo = healthRepo

        for sample in samples {
            if sample.sourceRevision.source.bundleIdentifier == ownBundleId { continue }
            let val = sample.quantity.doubleValue(for: unit) * multiplier
            let tsMs = Int64((sample.startDate.timeIntervalSince1970 * 1000.0).rounded())
            let metric = BodyMetric(
                id: UUID().uuidString,
                dateKey: DateKey.from(sample.startDate, timeZone: timeZone),
                metricType: metricType,
                value: val,
                unit: unitLabel,
                source: "healthkit",
                externalId: sample.uuid.uuidString,
                createdAt: tsMs,
                updatedAt: nowMs,
                deletedAt: nil,
                syncStatus: .pending
            )
            try repo.upsertExternalBodyMetric(metric)
        }
    }

    private func syncSleepSamples(startDate: Date, endDate: Date, nowMs: Int64, timeZone: TimeZone) async throws {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return }
        // Anchor to startOfDay(for: startDate) minus 18h so the boundary night's full 18:00..18:00 window is captured
        let startDayMidnight = StatsTimeZone.startOfDay(for: startDate, timeZone: timeZone)
        let queryStart = startDayMidnight.addingTimeInterval(-18 * 3600)
        let minDateKey = DateKey.from(startDate, timeZone: timeZone)

        let predicate = HKQuery.predicateForSamples(withStart: queryStart, end: endDate, options: .strictStartDate)
        let samples: [HKCategorySample] = (try? await fetchSamples(type: sleepType, predicate: predicate)) ?? []

        let rawSamples: [RawSleepSample] = samples.compactMap { sample in
            guard let stage = Self.mapSleepStage(sample.value) else { return nil }
            let tier = SleepAggregationEngine.classifySourceTier(
                productType: sample.sourceRevision.productType,
                bundleIdentifier: sample.sourceRevision.source.bundleIdentifier
            )
            return RawSleepSample(
                start: sample.startDate,
                end: sample.endDate,
                stage: stage,
                sourceTier: tier,
                bundleIdentifier: sample.sourceRevision.source.bundleIdentifier
            )
        }

        let aggregated = SleepAggregationEngine.aggregate(
            samples: rawSamples,
            excludingBundleId: ownBundleId,
            timeZone: timeZone,
            nowMs: nowMs
        )
        let repo = healthRepo
        for log in aggregated where log.dateKey >= minDateKey {
            try repo.upsertSleepLog(log)
        }
    }

    private func syncExternalWorkouts(startDate: Date, endDate: Date, nowMs: Int64, timeZone: TimeZone) async throws {
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
        let workouts: [HKWorkout] = (try? await fetchSamples(type: HKObjectType.workoutType(), predicate: predicate)) ?? []
        let repo = healthRepo

        for workout in workouts {
            if workout.sourceRevision.source.bundleIdentifier == ownBundleId { continue }
            let energyType = HKQuantityType(.activeEnergyBurned)
            let kcal = workout.statistics(for: energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let dist = workout.totalDistance?.doubleValue(for: .meter())
            let startedMs = Int64((workout.startDate.timeIntervalSince1970 * 1000.0).rounded())

            let activity = ExternalActivity(
                id: UUID().uuidString,
                dateKey: DateKey.from(workout.startDate, timeZone: timeZone),
                activityType: Self.workoutActivityName(workout.workoutActivityType),
                durationSec: Int(workout.duration.rounded()),
                activeKcal: kcal.map { Int($0.rounded()) },
                distanceM: dist,
                source: "healthkit",
                externalId: workout.uuid.uuidString,
                startedAt: startedMs,
                createdAt: startedMs,
                updatedAt: nowMs,
                deletedAt: nil,
                syncStatus: .pending
            )
            try repo.upsertExternalActivity(activity)
        }
    }

    private func fetchSamples<T: HKSample>(type: HKSampleType, predicate: NSPredicate) async throws -> [T] {
        try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [T]) ?? [])
                }
            }
            store.execute(query)
        }
    }

    private static func mapSleepStage(_ value: Int) -> SleepStage? {
        guard let stage = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        switch stage {
        case .asleepCore: return .asleepCore
        case .asleepDeep: return .asleepDeep
        case .asleepREM: return .asleepREM
        case .asleepUnspecified: return .asleepUnspecified
        case .awake: return .awake
        case .inBed: return nil
        @unknown default: return .asleepUnspecified
        }
    }

    private static func workoutActivityName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "跑步"
        case .cycling: return "骑行"
        case .walking: return "步行"
        case .swimming: return "游泳"
        case .yoga: return "瑜伽"
        case .hiking: return "徒步"
        case .highIntensityIntervalTraining: return "HIIT"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "力量训练"
        default: return "运动"
        }
    }

    private static func readObjectTypes() -> Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        if let mass = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(mass) }
        if let fat = HKObjectType.quantityType(forIdentifier: .bodyFatPercentage) { types.insert(fat) }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(energy) }
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
        if let dist = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(dist) }
        return types
    }

    public func fetchTodayPedometerSummary() async -> DailyPedometerSummary? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let now = Date()
        let window = StatsTimeZone.todayQueryWindow(now: now)
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end, options: .strictStartDate)

        let steps = await fetchCumulativeSum(identifier: .stepCount, unit: .count(), predicate: predicate)
        let distM = await fetchCumulativeSum(identifier: .distanceWalkingRunning, unit: .meter(), predicate: predicate)
        guard let steps else { return nil }
        return DailyPedometerSummary(
            dateKey: window.dateKey,
            steps: max(0, Int(steps.rounded())),
            distanceM: max(0, distM ?? 0)
        )
    }

    private func fetchCumulativeSum(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        predicate: NSPredicate
    ) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private static func shareSampleTypes() -> Set<HKSampleType> {
        var types: Set<HKSampleType> = [HKObjectType.workoutType()]
        if let mass = HKObjectType.quantityType(forIdentifier: .bodyMass) { types.insert(mass) }
        if let water = HKObjectType.quantityType(forIdentifier: .dietaryWater) { types.insert(water) }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(energy) }
        return types
    }
}
#endif
