import Foundation

public struct BodyMetric: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var dateKey: String
    public var metricType: BodyMetricType
    public var value: Double
    public var unit: String
    public var source: String
    public var externalId: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        dateKey: String,
        metricType: BodyMetricType,
        value: Double,
        unit: String = "kg",
        source: String = "manual",
        externalId: String? = nil,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.dateKey = dateKey
        self.metricType = metricType
        self.value = value
        self.unit = unit
        self.source = source
        self.externalId = externalId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct SleepLog: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var dateKey: String
    public var startAt: Int64
    public var endAt: Int64
    public var totalMinutes: Int
    public var deepMinutes: Int?
    public var remMinutes: Int?
    public var coreMinutes: Int?
    public var source: String
    public var externalId: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        dateKey: String,
        startAt: Int64,
        endAt: Int64,
        totalMinutes: Int,
        deepMinutes: Int? = nil,
        remMinutes: Int? = nil,
        coreMinutes: Int? = nil,
        source: String = "manual",
        externalId: String? = nil,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.dateKey = dateKey
        self.startAt = startAt
        self.endAt = endAt
        self.totalMinutes = totalMinutes
        self.deepMinutes = deepMinutes
        self.remMinutes = remMinutes
        self.coreMinutes = coreMinutes
        self.source = source
        self.externalId = externalId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct ExternalActivity: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var dateKey: String
    public var activityType: String
    public var durationSec: Int
    public var activeKcal: Int?
    public var distanceM: Double?
    public var source: String
    public var externalId: String?
    public var startedAt: Int64
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        dateKey: String,
        activityType: String,
        durationSec: Int,
        activeKcal: Int? = nil,
        distanceM: Double? = nil,
        source: String = "healthkit",
        externalId: String? = nil,
        startedAt: Int64,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.dateKey = dateKey
        self.activityType = activityType
        self.durationSec = durationSec
        self.activeKcal = activeKcal
        self.distanceM = distanceM
        self.source = source
        self.externalId = externalId
        self.startedAt = startedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct WeightTrendPoint: Sendable, Equatable {
    public let dateKey: String
    public let weightKg: Double
    public let movingAverage7dKg: Double
    public let source: String

    public init(dateKey: String, weightKg: Double, movingAverage7dKg: Double, source: String) {
        self.dateKey = dateKey
        self.weightKg = weightKg
        self.movingAverage7dKg = movingAverage7dKg
        self.source = source
    }
}

public struct DailyPedometerSummary: Sendable, Equatable {
    public let dateKey: String
    public let steps: Int
    public let distanceM: Double
    public let floorsAscended: Int?
    public let averagePaceSecPerKm: Double?

    public init(
        dateKey: String,
        steps: Int,
        distanceM: Double,
        floorsAscended: Int? = nil,
        averagePaceSecPerKm: Double? = nil
    ) {
        self.dateKey = dateKey
        self.steps = steps
        self.distanceM = distanceM
        self.floorsAscended = floorsAscended
        self.averagePaceSecPerKm = averagePaceSecPerKm
    }
}
