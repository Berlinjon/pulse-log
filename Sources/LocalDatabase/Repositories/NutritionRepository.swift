import Foundation
import CoreDomain

public struct NutritionRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    /// Idempotently upserts official seeded food items (`is_custom = 0`) while preserving `is_favorite`
    /// and never modifying user custom foods (`is_custom = 1`).
    public func upsertSeedFoods(_ foods: [FoodItem]) throws {
        try db.write { conn in
            let sql = """
            INSERT INTO food_items (
                id, name, category, kcal_per_100g, protein_g, carbs_g, fat_g,
                default_serving_label, default_serving_g, is_favorite, is_custom,
                created_at, updated_at, deleted_at, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, ?, NULL, 'synced')
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                category = excluded.category,
                kcal_per_100g = excluded.kcal_per_100g,
                protein_g = excluded.protein_g,
                carbs_g = excluded.carbs_g,
                fat_g = excluded.fat_g,
                default_serving_label = excluded.default_serving_label,
                default_serving_g = excluded.default_serving_g,
                updated_at = excluded.updated_at,
                deleted_at = NULL
            WHERE food_items.is_custom = 0;
            """
            for food in foods {
                try conn.execute(sql, arguments: [
                    .text(food.id),
                    .text(food.name),
                    .text(food.category),
                    .double(food.kcalPer100g),
                    .double(food.proteinG),
                    .double(food.carbsG),
                    .double(food.fatG),
                    .text(food.defaultServingLabel),
                    .double(food.defaultServingG),
                    .int64(food.createdAt),
                    .int64(food.updatedAt),
                ])
            }
        }
    }

    @discardableResult
    public func saveCustomFood(_ food: FoodItem) throws -> FoodItem {
        var saved = food
        saved.isCustom = true
        saved.syncStatus = .pending
        try db.write { conn in
            if let existing = try conn.queryOne(
                "SELECT is_custom FROM food_items WHERE id = ? LIMIT 1;",
                arguments: [.text(saved.id)]
            ), !existing.bool("is_custom") {
                throw SQLiteError.constraintViolation(
                    message: "Cannot overwrite official seeded food item '\(saved.id)'; create a new custom UUID instead."
                )
            }

            try conn.execute(
                """
                INSERT INTO food_items (
                    id, name, category, kcal_per_100g, protein_g, carbs_g, fat_g,
                    default_serving_label, default_serving_g, is_favorite, is_custom,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, NULL, 'pending')
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    category = excluded.category,
                    kcal_per_100g = excluded.kcal_per_100g,
                    protein_g = excluded.protein_g,
                    carbs_g = excluded.carbs_g,
                    fat_g = excluded.fat_g,
                    default_serving_label = excluded.default_serving_label,
                    default_serving_g = excluded.default_serving_g,
                    is_favorite = excluded.is_favorite,
                    is_custom = 1,
                    updated_at = excluded.updated_at,
                    deleted_at = NULL,
                    sync_status = 'pending';
                """,
                arguments: [
                    .text(saved.id),
                    .text(saved.name),
                    .text(saved.category),
                    .double(saved.kcalPer100g),
                    .double(saved.proteinG),
                    .double(saved.carbsG),
                    .double(saved.fatG),
                    .text(saved.defaultServingLabel),
                    .double(saved.defaultServingG),
                    .bool(saved.isFavorite),
                    .int64(saved.createdAt),
                    .int64(saved.updatedAt),
                ]
            )
        }
        return saved
    }

    public func setFavorite(foodId: String, isFavorite: Bool, at timestampMs: Int64 = DateKey.nowUnixMs()) throws {
        try db.write { conn in
            try conn.execute(
                """
                UPDATE food_items
                SET is_favorite = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ? AND deleted_at IS NULL;
                """,
                arguments: [.bool(isFavorite), .int64(timestampMs), .text(foodId)]
            )
        }
    }

    public func searchFoods(query: String?, favoritesOnly: Bool, limit: Int = 50) throws -> [FoodItem] {
        try db.read { conn in
            var conditions = ["deleted_at IS NULL"]
            var args: [SQLiteValue] = []

            if favoritesOnly {
                conditions.append("is_favorite = 1")
            }
            if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
                let escaped = q
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "%", with: "\\%")
                    .replacingOccurrences(of: "_", with: "\\_")
                let pattern = "%\(escaped)%"
                conditions.append("(name LIKE ? ESCAPE '\\' OR category LIKE ? ESCAPE '\\')")
                args.append(.text(pattern))
                args.append(.text(pattern))
            }

            args.append(.int(limit))
            let sql = """
            SELECT * FROM food_items
            WHERE \(conditions.joined(separator: " AND "))
            ORDER BY is_favorite DESC, is_custom DESC, name ASC
            LIMIT ?;
            """
            return try conn.query(sql, arguments: args).map { try FoodItem.from(row: $0) }
        }
    }

    public func countFoods() throws -> Int {
        try db.read { conn in
            try conn.queryScalarInt("SELECT COUNT(*) FROM food_items WHERE deleted_at IS NULL;") ?? 0
        }
    }

    @discardableResult
    public func addMealEntry(_ entry: MealEntry) throws -> MealEntry {
        var saved = entry
        saved.syncStatus = .pending
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO meal_entries (
                    id, date_key, meal_type, food_item_id, food_name_snapshot, serving_grams,
                    kcal, protein_g, carbs_g, fat_g, created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(saved.id),
                    .text(saved.dateKey),
                    .text(saved.mealType.rawValue),
                    .optionalText(saved.foodItemId),
                    .text(saved.foodNameSnapshot),
                    .double(saved.servingGrams),
                    .double(saved.kcal),
                    .double(saved.proteinG),
                    .double(saved.carbsG),
                    .double(saved.fatG),
                    .int64(saved.createdAt),
                    .int64(saved.updatedAt),
                ]
            )
        }
        return saved
    }

    public func copyMealGroup(
        fromDateKey: String,
        mealType: MealType,
        toDateKey: String,
        nowMs: Int64
    ) throws -> [MealEntry] {
        try db.write { conn in
            let rows = try conn.query(
                """
                SELECT * FROM meal_entries
                WHERE date_key = ? AND meal_type = ? AND deleted_at IS NULL
                ORDER BY created_at ASC;
                """,
                arguments: [.text(fromDateKey), .text(mealType.rawValue)]
            )
            let originals = try rows.map { try MealEntry.from(row: $0) }
            var clones: [MealEntry] = []
            for (idx, orig) in originals.enumerated() {
                let ts = nowMs + Int64(idx)
                let clone = MealEntry(
                    id: UUID().uuidString,
                    dateKey: toDateKey,
                    mealType: mealType,
                    foodItemId: orig.foodItemId,
                    foodNameSnapshot: orig.foodNameSnapshot,
                    servingGrams: orig.servingGrams,
                    kcal: orig.kcal,
                    proteinG: orig.proteinG,
                    carbsG: orig.carbsG,
                    fatG: orig.fatG,
                    createdAt: ts,
                    updatedAt: ts,
                    deletedAt: nil,
                    syncStatus: .pending
                )
                try conn.execute(
                    """
                    INSERT INTO meal_entries (
                        id, date_key, meal_type, food_item_id, food_name_snapshot, serving_grams,
                        kcal, protein_g, carbs_g, fat_g, created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
                    """,
                    arguments: [
                        .text(clone.id),
                        .text(clone.dateKey),
                        .text(clone.mealType.rawValue),
                        .optionalText(clone.foodItemId),
                        .text(clone.foodNameSnapshot),
                        .double(clone.servingGrams),
                        .double(clone.kcal),
                        .double(clone.proteinG),
                        .double(clone.carbsG),
                        .double(clone.fatG),
                        .int64(clone.createdAt),
                        .int64(clone.updatedAt),
                    ]
                )
                clones.append(clone)
            }
            return clones
        }
    }

    public func softDeleteMealEntry(id: String, at timestampMs: Int64) throws {
        try db.write { conn in
            try conn.execute(
                """
                UPDATE meal_entries
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ?;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(id)]
            )
        }
    }

    public func fetchMealEntries(dateKey: String) throws -> [MealEntry] {
        try db.read { conn in
            try conn.query(
                """
                SELECT * FROM meal_entries
                WHERE date_key = ? AND deleted_at IS NULL
                ORDER BY created_at ASC;
                """,
                arguments: [.text(dateKey)]
            ).map { try MealEntry.from(row: $0) }
        }
    }
}
