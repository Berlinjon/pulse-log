import Foundation
import CoreDomain

extension FoodItem {
    static func from(row: SQLiteRow) throws -> FoodItem {
        FoodItem(
            id: try row.requiredString("id"),
            name: try row.requiredString("name"),
            category: try row.requiredString("category"),
            kcalPer100g: try row.requiredDouble("kcal_per_100g"),
            proteinG: try row.requiredDouble("protein_g"),
            carbsG: try row.requiredDouble("carbs_g"),
            fatG: try row.requiredDouble("fat_g"),
            defaultServingLabel: row.string("default_serving_label") ?? "100克",
            defaultServingG: row.double("default_serving_g") ?? 100,
            isFavorite: row.bool("is_favorite"),
            isCustom: row.bool("is_custom"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension MealEntry {
    static func from(row: SQLiteRow) throws -> MealEntry {
        MealEntry(
            id: try row.requiredString("id"),
            dateKey: try row.requiredString("date_key"),
            mealType: MealType(rawValue: try row.requiredString("meal_type")) ?? .snack,
            foodItemId: row.string("food_item_id"),
            foodNameSnapshot: try row.requiredString("food_name_snapshot"),
            servingGrams: try row.requiredDouble("serving_grams"),
            kcal: try row.requiredDouble("kcal"),
            proteinG: row.double("protein_g") ?? 0,
            carbsG: row.double("carbs_g") ?? 0,
            fatG: row.double("fat_g") ?? 0,
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}

extension WaterLog {
    static func from(row: SQLiteRow) throws -> WaterLog {
        WaterLog(
            id: try row.requiredString("id"),
            dateKey: try row.requiredString("date_key"),
            amountMl: try row.requiredInt("amount_ml"),
            loggedAt: try row.requiredInt64("logged_at"),
            externalId: row.string("external_id"),
            createdAt: try row.requiredInt64("created_at"),
            updatedAt: try row.requiredInt64("updated_at"),
            deletedAt: row.int64("deleted_at"),
            syncStatus: SyncStatus(rawValue: row.string("sync_status") ?? "") ?? .pending
        )
    }
}
