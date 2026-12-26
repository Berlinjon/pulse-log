import Foundation

/// Compact workout progress snapshot pushed from iPhone SQLite to Apple Watch.
public struct WatchWorkoutSummary: Codable, Equatable, Sendable {
    public let sessionTitle: String
    public let activeExerciseNameZh: String?
    public let nextSetId: String?
    public let nextSetLabel: String?
    public let completedSetsCount: Int
    public let totalSetsCount: Int

    public init(
        sessionTitle: String,
        activeExerciseNameZh: String?,
        nextSetId: String?,
        nextSetLabel: String?,
        completedSetsCount: Int,
        totalSetsCount: Int
    ) {
        self.sessionTitle = sessionTitle
        self.activeExerciseNameZh = activeExerciseNameZh
        self.nextSetId = nextSetId
        self.nextSetLabel = nextSetLabel
        self.completedSetsCount = completedSetsCount
        self.totalSetsCount = totalSetsCount
    }
}

/// Read-only state snapshot delivered over WatchConnectivity (`WCSession`).
/// iPhone SQLite remains the single source of truth.
public struct WatchSnapshot: Codable, Equatable, Sendable {
    public static let messageKey = "pulselog_watch_snapshot_v1"

    public let updatedAtMs: Int64
    public let todayKcalRemaining: Int
    public let todayKcalConsumed: Int
    public let todayKcalTarget: Int
    public let todayWaterMl: Int
    public let todayWaterTargetMl: Int
    public let streakDays: Int
    public let restTimerRemainingSec: Int
    public let restTimerEndAtMs: Int64?
    public let activeWorkout: WatchWorkoutSummary?

    public init(
        updatedAtMs: Int64,
        todayKcalRemaining: Int,
        todayKcalConsumed: Int,
        todayKcalTarget: Int,
        todayWaterMl: Int,
        todayWaterTargetMl: Int,
        streakDays: Int,
        restTimerRemainingSec: Int,
        restTimerEndAtMs: Int64?,
        activeWorkout: WatchWorkoutSummary?
    ) {
        self.updatedAtMs = updatedAtMs
        self.todayKcalRemaining = todayKcalRemaining
        self.todayKcalConsumed = todayKcalConsumed
        self.todayKcalTarget = todayKcalTarget
        self.todayWaterMl = todayWaterMl
        self.todayWaterTargetMl = todayWaterTargetMl
        self.streakDays = streakDays
        self.restTimerRemainingSec = restTimerRemainingSec
        self.restTimerEndAtMs = restTimerEndAtMs
        self.activeWorkout = activeWorkout
    }

    /// Returns `true` when any user-visible Watch field differs from `other`
    /// (ignoring `updatedAtMs` and per-second `restTimerRemainingSec` ticks when `restTimerEndAtMs` is unchanged).
    public func hasMeaningfulChanges(comparedTo other: WatchSnapshot) -> Bool {
        todayKcalRemaining != other.todayKcalRemaining
            || todayKcalConsumed != other.todayKcalConsumed
            || todayKcalTarget != other.todayKcalTarget
            || todayWaterMl != other.todayWaterMl
            || todayWaterTargetMl != other.todayWaterTargetMl
            || streakDays != other.streakDays
            || restTimerEndAtMs != other.restTimerEndAtMs
            || activeWorkout != other.activeWorkout
    }

    public func encodedDictionary() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [Self.messageKey: data]
    }

    public static func decode(from dictionary: [String: Any]) -> WatchSnapshot? {
        guard let data = dictionary[messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchSnapshot.self, from: data)
    }
}

/// Remote commands sent from Apple Watch to iPhone over WatchConnectivity.
public enum WatchCommand: Codable, Equatable, Sendable {
    public static let messageKey = "pulselog_watch_command_v1"

    case requestSnapshot
    case addWater(ml: Int)
    case undoLastWater
    case completeSet(setId: String)
    case adjustRestTimer(deltaSec: Int)
    case skipRestTimer

    public func encodedDictionary() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [Self.messageKey: data]
    }

    public static func decode(from dictionary: [String: Any]) -> WatchCommand? {
        guard let data = dictionary[messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchCommand.self, from: data)
    }
}
