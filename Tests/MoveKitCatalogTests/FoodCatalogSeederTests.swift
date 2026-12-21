import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase
@testable import MoveKitCatalog

@Suite("FoodCatalogSeeder Tests")
struct FoodCatalogSeederTests {
    @Test("Food seed imports at least 150 valid Chinese & fitness foods")
    func testFoodSeedImportsAtLeast150ValidChineseFoods() throws {
        let db = try AppDatabase.makeInMemory()
        let seeder = FoodCatalogSeeder()
        let count = try seeder.seedIfNeeded(into: db)
        #expect(count >= 150)

        let repo = NutritionRepository(db: db)
        let all = try repo.searchFoods(query: nil, favoritesOnly: false, limit: 300)
        #expect(all.count >= 150)
        for food in all {
            #expect(!food.name.isEmpty)
            #expect(food.kcalPer100g >= 0)
            #expect(food.proteinG >= 0)
            #expect(food.carbsG >= 0)
            #expect(food.fatG >= 0)
            #expect(food.defaultServingG > 0)
        }

        #expect(!(try repo.searchFoods(query: "鸡胸肉", favoritesOnly: false)).isEmpty)
        #expect(!(try repo.searchFoods(query: "米饭", favoritesOnly: false)).isEmpty)
        #expect(!(try repo.searchFoods(query: "鸡蛋", favoritesOnly: false)).isEmpty)
    }

    @Test("Food reseed preserves favorites and user custom foods")
    func testFoodReseedPreservesFavoritesAndCustomFoods() throws {
        let db = try AppDatabase.makeInMemory()
        let seeder = FoodCatalogSeeder()
        let repo = NutritionRepository(db: db)

        let initialCount = try seeder.seedIfNeeded(into: db)
        #expect(initialCount >= 150)

        let chicken = try repo.searchFoods(query: "鸡胸肉", favoritesOnly: false).first!
        try repo.setFavorite(foodId: chicken.id, isFavorite: true)

        _ = try repo.saveCustomFood(FoodItem(
            id: "user-custom-oats",
            name: "自制燕麦碗",
            category: "常见餐食",
            kcalPer100g: 145,
            proteinG: 8,
            carbsG: 22,
            fatG: 3,
            defaultServingLabel: "1碗",
            defaultServingG: 300,
            isFavorite: true,
            isCustom: true,
            createdAt: 10_000,
            updatedAt: 10_000
        ))

        // No-op when version unchanged
        #expect(try seeder.seedIfNeeded(into: db) == 0)

        // Forced reseed preserves favorites and custom food
        let reseeded = try seeder.seedIfNeeded(into: db, force: true)
        #expect(reseeded == initialCount)
        #expect(try repo.countFoods() == initialCount + 1)

        let favs = try repo.searchFoods(query: nil, favoritesOnly: true, limit: 50)
        let favIds = Set(favs.map(\.id))
        #expect(favIds.contains(chicken.id))
        #expect(favIds.contains("user-custom-oats"))
    }
}
