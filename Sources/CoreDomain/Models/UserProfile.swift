import Foundation

public enum BiologicalSex: String, Codable, Sendable, Equatable, CaseIterable {
    case male
    case female
}

public enum ActivityLevel: String, Codable, Sendable, Equatable, CaseIterable {
    case sedentary
    case light
    case moderate
    case active
    case veryActive = "very_active"

    public var tdeeMultiplier: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .active: return 1.725
        case .veryActive: return 1.9
        }
    }
}

public enum GoalType: String, Codable, Sendable, Equatable, CaseIterable {
    case cut
    case maintain
    case bulk
}

public struct UserProfile: Identifiable, Codable, Sendable, Equatable {
    public static let singletonId = "default-profile"

    public let id: String
    public var biologicalSex: BiologicalSex?
    public var birthYear: Int?
    public var birthMonth: Int?
    public var heightCm: Double?
    public var activityLevel: ActivityLevel?
    public var goalType: GoalType?
    public var targetWeightKg: Double?
    public var dailyKcalTarget: Int
    public var proteinTargetG: Int
    public var carbsTargetG: Int
    public var fatTargetG: Int
    public var dailyWaterMlTarget: Int
    public var dailySleepMinTarget: Int
    public var defaultRestSec: Int
    public var unitSystem: String
    public var onboardingDismissed: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UserProfile.singletonId,
        biologicalSex: BiologicalSex? = nil,
        birthYear: Int? = nil,
        birthMonth: Int? = nil,
        heightCm: Double? = nil,
        activityLevel: ActivityLevel? = nil,
        goalType: GoalType? = nil,
        targetWeightKg: Double? = nil,
        dailyKcalTarget: Int = 2000,
        proteinTargetG: Int = 150,
        carbsTargetG: Int = 200,
        fatTargetG: Int = 65,
        dailyWaterMlTarget: Int = 2000,
        dailySleepMinTarget: Int = 450,
        defaultRestSec: Int = 90,
        unitSystem: String = "metric",
        onboardingDismissed: Bool = false,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.biologicalSex = biologicalSex
        self.birthYear = birthYear
        self.birthMonth = birthMonth
        self.heightCm = heightCm
        self.activityLevel = activityLevel
        self.goalType = goalType
        self.targetWeightKg = targetWeightKg
        self.dailyKcalTarget = dailyKcalTarget
        self.proteinTargetG = proteinTargetG
        self.carbsTargetG = carbsTargetG
        self.fatTargetG = fatTargetG
        self.dailyWaterMlTarget = dailyWaterMlTarget
        self.dailySleepMinTarget = dailySleepMinTarget
        self.defaultRestSec = defaultRestSec
        self.unitSystem = unitSystem
        self.onboardingDismissed = onboardingDismissed
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }

    public static func defaultProfile(nowMs: Int64 = DateKey.nowUnixMs()) -> UserProfile {
        UserProfile(
            id: singletonId,
            dailyKcalTarget: 2000,
            proteinTargetG: 150,
            carbsTargetG: 200,
            fatTargetG: 65,
            dailyWaterMlTarget: 2000,
            dailySleepMinTarget: 450,
            defaultRestSec: 90,
            unitSystem: "metric",
            onboardingDismissed: false,
            createdAt: nowMs,
            updatedAt: nowMs,
            deletedAt: nil,
            syncStatus: .pending
        )
    }
}
