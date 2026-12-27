import Foundation

public struct Exercise: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let slug: String
    public var nameZh: String
    public var nameEn: String
    public var aliases: [String]
    public var descriptionZh: String
    public var primaryMuscles: [MuscleGroup]
    public var secondaryMuscles: [MuscleGroup]
    public var equipment: [String]
    public var movementPatterns: [String]
    public var difficulty: String
    public var trackingType: ExerciseTrackingType
    public var met: Double
    public var isCustom: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String,
        slug: String,
        nameZh: String,
        nameEn: String,
        aliases: [String],
        descriptionZh: String,
        primaryMuscles: [MuscleGroup],
        secondaryMuscles: [MuscleGroup],
        equipment: [String],
        movementPatterns: [String],
        difficulty: String,
        trackingType: ExerciseTrackingType,
        met: Double,
        isCustom: Bool,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.slug = slug
        self.nameZh = nameZh
        self.nameEn = nameEn
        self.aliases = aliases
        self.descriptionZh = descriptionZh
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.movementPatterns = movementPatterns
        self.difficulty = difficulty
        self.trackingType = trackingType
        self.met = met
        self.isCustom = isCustom
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }

    /// Returns the display name for the requested language, falling back safely if one field is empty.
    public func localizedName(for language: AppLanguage = .current) -> String {
        switch language {
        case .zhHans:
            return nameZh.isEmpty ? nameEn : nameZh
        case .en:
            return nameEn.isEmpty ? nameZh : nameEn
        }
    }
}

public struct WorkoutTemplate: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var notes: String?
    public var isStarter: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        name: String,
        notes: String? = nil,
        isStarter: Bool = false,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.isStarter = isStarter
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct WorkoutTemplateItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let templateId: String
    public let exerciseId: String
    public var orderIndex: Int
    public var defaultSets: Int
    public var defaultReps: Int?
    public var defaultRestSec: Int?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        templateId: String,
        exerciseId: String,
        orderIndex: Int,
        defaultSets: Int = 3,
        defaultReps: Int? = 10,
        defaultRestSec: Int? = nil,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.templateId = templateId
        self.exerciseId = exerciseId
        self.orderIndex = orderIndex
        self.defaultSets = defaultSets
        self.defaultReps = defaultReps
        self.defaultRestSec = defaultRestSec
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct WorkoutSession: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var templateId: String?
    public var title: String
    public var startedAt: Int64
    public var endedAt: Int64?
    public var totalVolumeKg: Double
    public var estimatedKcal: Int?
    public var notes: String?
    public var externalId: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        templateId: String? = nil,
        title: String,
        startedAt: Int64,
        endedAt: Int64? = nil,
        totalVolumeKg: Double = 0,
        estimatedKcal: Int? = nil,
        notes: String? = nil,
        externalId: String? = nil,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.templateId = templateId
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.totalVolumeKg = totalVolumeKg
        self.estimatedKcal = estimatedKcal
        self.notes = notes
        self.externalId = externalId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct WorkoutSet: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let sessionId: String
    public let exerciseId: String
    public var orderIndex: Int
    public var setNumber: Int
    public var setType: SetType
    public var weightKg: Double?
    public var reps: Int?
    public var durationSec: Int?
    public var distanceM: Double?
    public var rpe: Double?
    public var isCompleted: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        sessionId: String,
        exerciseId: String,
        orderIndex: Int,
        setNumber: Int,
        setType: SetType = .working,
        weightKg: Double? = nil,
        reps: Int? = nil,
        durationSec: Int? = nil,
        distanceM: Double? = nil,
        rpe: Double? = nil,
        isCompleted: Bool = false,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.sessionId = sessionId
        self.exerciseId = exerciseId
        self.orderIndex = orderIndex
        self.setNumber = setNumber
        self.setType = setType
        self.weightKg = weightKg
        self.reps = reps
        self.durationSec = durationSec
        self.distanceM = distanceM
        self.rpe = rpe
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}
