import Foundation

public struct FoodItem: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    public var category: String
    public var kcalPer100g: Double
    public var proteinG: Double
    public var carbsG: Double
    public var fatG: Double
    public var defaultServingLabel: String
    public var defaultServingG: Double
    public var isFavorite: Bool
    public var isCustom: Bool
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        name: String,
        category: String,
        kcalPer100g: Double,
        proteinG: Double,
        carbsG: Double,
        fatG: Double,
        defaultServingLabel: String = "100克",
        defaultServingG: Double = 100,
        isFavorite: Bool = false,
        isCustom: Bool = false,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.kcalPer100g = kcalPer100g
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.defaultServingLabel = defaultServingLabel
        self.defaultServingG = defaultServingG
        self.isFavorite = isFavorite
        self.isCustom = isCustom
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct MealEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var dateKey: String
    public var mealType: MealType
    public var foodItemId: String?
    public var foodNameSnapshot: String
    public var servingGrams: Double
    public var kcal: Double
    public var proteinG: Double
    public var carbsG: Double
    public var fatG: Double
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        dateKey: String,
        mealType: MealType,
        foodItemId: String? = nil,
        foodNameSnapshot: String,
        servingGrams: Double,
        kcal: Double,
        proteinG: Double = 0,
        carbsG: Double = 0,
        fatG: Double = 0,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.dateKey = dateKey
        self.mealType = mealType
        self.foodItemId = foodItemId
        self.foodNameSnapshot = foodNameSnapshot
        self.servingGrams = servingGrams
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}

public struct WaterLog: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public var dateKey: String
    public var amountMl: Int
    public var loggedAt: Int64
    public var externalId: String?
    public var createdAt: Int64
    public var updatedAt: Int64
    public var deletedAt: Int64?
    public var syncStatus: SyncStatus

    public init(
        id: String = UUID().uuidString,
        dateKey: String,
        amountMl: Int,
        loggedAt: Int64,
        externalId: String? = nil,
        createdAt: Int64,
        updatedAt: Int64,
        deletedAt: Int64? = nil,
        syncStatus: SyncStatus = .pending
    ) {
        self.id = id
        self.dateKey = dateKey
        self.amountMl = amountMl
        self.loggedAt = loggedAt
        self.externalId = externalId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.syncStatus = syncStatus
    }
}
