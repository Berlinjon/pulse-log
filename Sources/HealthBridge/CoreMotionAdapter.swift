import Foundation
import CoreDomain
import LocalDatabase

#if canImport(CoreMotion) && os(iOS)
import CoreMotion

/// Free Personal Team compatible iOS activity adapter backed by CoreMotion (`CMPedometer` + `CMMotionActivityManager`).
/// Requires zero paid Apple Developer entitlements and automatically reads up to 7 days of steps,
/// distance, pace, floors, and walking/running/cycling segments on physical iPhones.
public final class CoreMotionAdapter: HealthDataSourceProtocol, HealthDataSourceDatabaseRebindable, @unchecked Sendable {
    private let pedometer: CMPedometer
    private let activityManager: CMMotionActivityManager
    private let queryQueue: OperationQueue
    private let repoLock = NSLock()
    private var _healthRepo: HealthMetricsRepository

    public var providerDisplayName: String {
        "iPhone 运动协处理器（免费账号直读）"
    }

    public var authorizationState: HealthAuthorizationState {
        let pedometerAvailable = CMPedometer.isStepCountingAvailable()
        let activityAvailable = CMMotionActivityManager.isActivityAvailable()
        guard pedometerAvailable || activityAvailable else {
            return .unavailable
        }

        let pedStatus = CMPedometer.authorizationStatus()
        let actStatus = CMMotionActivityManager.authorizationStatus()
        if pedStatus == .denied || pedStatus == .restricted
            || actStatus == .denied || actStatus == .restricted {
            return .denied
        }
        if pedStatus == .authorized || actStatus == .authorized {
            return .authorized
        }
        return .notDetermined
    }

    public init(database: AppDatabase) {
        self.pedometer = CMPedometer()
        self.activityManager = CMMotionActivityManager()
        let q = OperationQueue()
        q.name = "com.pulselog.coremotion"
        q.maxConcurrentOperationCount = 1
        self.queryQueue = q
        self._healthRepo = HealthMetricsRepository(db: database)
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
        let pedometerAvailable = CMPedometer.isStepCountingAvailable()
        let activityAvailable = CMMotionActivityManager.isActivityAvailable()
        guard pedometerAvailable || activityAvailable else {
            return false
        }

        if CMPedometer.authorizationStatus() == .denied || CMPedometer.authorizationStatus() == .restricted {
            return false
        }

        // Trigger the iOS Motion & Fitness permission prompt via a lightweight query.
        let now = Date()
        let timeZone = StatsTimeZone.resolvedTimeZone()
        let start = StatsTimeZone.startOfDay(for: now, timeZone: timeZone)
        if pedometerAvailable {
            let probe = await queryPedometer(from: start, to: now)
            if probe != nil {
                return true
            }
            return CMPedometer.authorizationStatus() == .authorized
        }

        if activityAvailable {
            let events = await queryMotionEvents(from: now.addingTimeInterval(-3600), to: now)
            return !events.isEmpty || CMMotionActivityManager.authorizationStatus() == .authorized
        }

        return false
    }

    private struct PedometerSnapshot: Sendable {
        let steps: Int
        let distanceM: Double
        let floorsAscended: Int?
        let averagePaceSecPerKm: Double?
    }

    public func fetchTodayPedometerSummary() async -> DailyPedometerSummary? {
        guard CMPedometer.isStepCountingAvailable() else { return nil }
        let now = Date()
        let window = StatsTimeZone.todayQueryWindow(now: now)
        guard let snap = await queryPedometer(from: window.start, to: window.end) else {
            return nil
        }

        return DailyPedometerSummary(
            dateKey: window.dateKey,
            steps: snap.steps,
            distanceM: snap.distanceM,
            floorsAscended: snap.floorsAscended,
            averagePaceSecPerKm: snap.averagePaceSecPerKm
        )
    }

    public func syncRecentBodyMetricsAndSleep(days: Int = 7) async throws {
        guard CMMotionActivityManager.isActivityAvailable() else { return }

        let now = Date()
        let timeZone = StatsTimeZone.resolvedTimeZone()
        // CoreMotion stores up to 7 days of historical motion activities on-device.
        let cappedDays = max(1, min(7, days))
        let startDate = StatsTimeZone.date(byAdding: .day, value: -cappedDays, to: now, timeZone: timeZone)
            ?? now.addingTimeInterval(-Double(cappedDays) * 86400)

        let rawEvents = await queryMotionEvents(from: startDate, to: now)
        let segments = MotionActivityAggregator.extractSegments(from: rawEvents, windowEnd: now)
        guard !segments.isEmpty else { return }

        let nowMs = DateKey.nowUnixMs()
        let repo = healthRepo
        let canQueryDistance = CMPedometer.isDistanceAvailable()

        for segment in segments {
            var distanceM: Double?
            if canQueryDistance && (segment.kind == .walking || segment.kind == .running) {
                if let snap = await queryPedometer(from: segment.startDate, to: segment.endDate) {
                    distanceM = snap.distanceM
                }
            }
            let activity = MotionActivityAggregator.makeExternalActivity(
                from: segment,
                distanceM: distanceM,
                timeZone: timeZone,
                nowMs: nowMs
            )
            try repo.upsertExternalActivity(activity)
        }
    }

    public func writeWorkoutSession(_ session: WorkoutSession) async throws -> String? { nil }
    public func writeWaterLog(_ log: WaterLog) async throws -> String? { nil }
    public func writeBodyMetric(_ metric: BodyMetric) async throws -> String? { nil }

    // MARK: - Private CoreMotion Async Wrappers

    private func queryPedometer(from start: Date, to end: Date) async -> PedometerSnapshot? {
        await withCheckedContinuation { continuation in
            pedometer.queryPedometerData(from: start, to: end) { data, error in
                guard error == nil, let data else {
                    continuation.resume(returning: nil)
                    return
                }
                let snap = PedometerSnapshot(
                    steps: max(0, data.numberOfSteps.intValue),
                    distanceM: max(0, data.distance?.doubleValue ?? 0),
                    floorsAscended: data.floorsAscended?.intValue,
                    averagePaceSecPerKm: data.averageActivePace.map { $0.doubleValue * 1000.0 }
                )
                continuation.resume(returning: snap)
            }
        }
    }

    private func queryMotionEvents(from start: Date, to end: Date) async -> [RawMotionActivityEvent] {
        await withCheckedContinuation { continuation in
            activityManager.queryActivityStarting(from: start, to: end, to: queryQueue) { activities, error in
                guard error == nil, let activities else {
                    continuation.resume(returning: [])
                    return
                }
                let mapped: [RawMotionActivityEvent] = activities.map { item in
                    let kind: MotionActivityKind
                    if item.running {
                        kind = .running
                    } else if item.cycling {
                        kind = .cycling
                    } else if item.walking {
                        kind = .walking
                    } else if item.automotive {
                        kind = .automotive
                    } else if item.stationary {
                        kind = .stationary
                    } else {
                        kind = .unknown
                    }

                    let confidence: MotionActivityConfidenceLevel
                    switch item.confidence {
                    case .high: confidence = .high
                    case .medium: confidence = .medium
                    case .low: confidence = .low
                    @unknown default: confidence = .low
                    }

                    return RawMotionActivityEvent(
                        startDate: item.startDate,
                        kind: kind,
                        confidence: confidence
                    )
                }
                continuation.resume(returning: mapped)
            }
        }
    }
}
#endif
