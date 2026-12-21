import Foundation
import CoreDomain
import LocalDatabase

public struct FoodCatalogSeeder: Sendable {
    public static let seedVersion = "foods-zh-cn-v1"
    private static let metaKey = "foods_zh_cn_version"

    private let bundle: Bundle

    public init(bundle: Bundle? = nil) {
        self.bundle = bundle ?? .module
    }

    public func loadBundledFoods(nowMs: Int64 = DateKey.nowUnixMs()) throws -> [FoodItem] {
        guard let url = bundle.url(forResource: "foods_zh_cn", withExtension: "json") else {
            throw MoveKitCatalogError.missingResource("foods_zh_cn.json")
        }
        let data = try Data(contentsOf: url)
        let dto = try JSONDecoder().decode(RawFoodsResourceDTO.self, from: data)
        return dto.foods.map { raw in
            FoodItem(
                id: raw.id,
                name: raw.name,
                category: raw.category,
                kcalPer100g: raw.kcalPer100g,
                proteinG: raw.proteinG,
                carbsG: raw.carbsG,
                fatG: raw.fatG,
                defaultServingLabel: raw.defaultServingLabel,
                defaultServingG: raw.defaultServingG,
                isFavorite: false,
                isCustom: false,
                createdAt: nowMs,
                updatedAt: nowMs,
                deletedAt: nil,
                syncStatus: .synced
            )
        }
    }

    @discardableResult
    public func seedIfNeeded(into db: AppDatabase, force: Bool = false) throws -> Int {
        if !force {
            let installed: String? = try db.read { conn in
                try conn.queryScalarString(
                    "SELECT value FROM catalog_meta WHERE key = ? LIMIT 1;",
                    arguments: [.text(Self.metaKey)]
                )
            }
            if installed == Self.seedVersion {
                return 0
            }
        }

        let foods = try loadBundledFoods()
        let repo = NutritionRepository(db: db)
        try repo.upsertSeedFoods(foods)

        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO catalog_meta (key, value) VALUES (?, ?)
                ON CONFLICT(key) DO UPDATE SET value = excluded.value;
                """,
                arguments: [.text(Self.metaKey), .text(Self.seedVersion)]
            )
        }
        return foods.count
    }
}

private struct RawFoodsResourceDTO: Decodable {
    let version: String
    let foods: [RawFoodDTO]
}

private struct RawFoodDTO: Decodable {
    let id: String
    let name: String
    let category: String
    let kcalPer100g: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let defaultServingLabel: String
    let defaultServingG: Double
}
