import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase

@Suite("NutritionRepository & WaterRepository Tests")
struct NutritionAndWaterRepositoryTests {
    @Test("Meal snapshot remains immutable after editing custom food item")
    func testMealSnapshotRemainsImmutableAfterEditingCustomFood() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = NutritionRepository(db: db)

        let customFood = try repo.saveCustomFood(FoodItem(
            id: "food-custom-1",
            name: "自制鸡胸便当",
            category: "常见餐食",
            kcalPer100g: 150,
            proteinG: 20,
            carbsG: 12,
            fatG: 3,
            defaultServingLabel: "1份",
            defaultServingG: 300,
            isFavorite: false,
            isCustom: true,
            createdAt: 1_000,
            updatedAt: 1_000
        ))

        let logged = try repo.addMealEntry(MealEntry(
            id: "meal-1",
            dateKey: "2026-12-21",
            mealType: .lunch,
            foodItemId: customFood.id,
            foodNameSnapshot: customFood.name,
            servingGrams: 300,
            kcal: 450,
            proteinG: 60,
            carbsG: 36,
            fatG: 9,
            createdAt: 2_000,
            updatedAt: 2_000
        ))
        #expect(logged.kcal == 450)

        var editedFood = customFood
        editedFood.name = "自制鸡胸便当(新版)"
        editedFood.kcalPer100g = 220
        editedFood.updatedAt = 3_000
        _ = try repo.saveCustomFood(editedFood)

        let entries = try repo.fetchMealEntries(dateKey: "2026-12-21")
        #expect(entries.count == 1)
        #expect(entries[0].foodNameSnapshot == "自制鸡胸便当")
        #expect(entries[0].kcal == 450)
    }

    @Test("Quick calorie entry works with nil foodItemId and feeds daily summary")
    func testQuickCalorieEntryWithNilFoodItemId() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = NutritionRepository(db: db)
        let profileRepo = UserProfileRepository(db: db)
        let profile = try profileRepo.fetchOrCreateDefault()

        _ = try repo.addMealEntry(MealEntry(
            id: "quick-1",
            dateKey: "2026-12-21",
            mealType: .dinner,
            foodItemId: nil,
            foodNameSnapshot: "外卖盖饭",
            servingGrams: 1,
            kcal: 650,
            proteinG: 25,
            carbsG: 80,
            fatG: 22,
            createdAt: 1_000,
            updatedAt: 1_000
        ))

        let entries = try repo.fetchMealEntries(dateKey: "2026-12-21")
        let summary = NutritionCalculator.dailySummary(entries: entries, waterLogs: [], profile: profile)
        #expect(entries.count == 1)
        #expect(entries[0].foodItemId == nil)
        #expect(summary.totalKcal == 650)
        #expect(summary.remainingKcal == 1350)
    }

    @Test("Copying previous meal group clones entries with fresh UUIDs and pending sync status")
    func testCopyPreviousMealGroupClonesWithFreshUUIDs() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = NutritionRepository(db: db)

        let e1 = try repo.addMealEntry(MealEntry(
            id: "b1", dateKey: "2026-12-20", mealType: .breakfast, foodItemId: nil,
            foodNameSnapshot: "蛋白粉 1 勺", servingGrams: 30, kcal: 120, proteinG: 24, carbsG: 3, fatG: 1.5,
            createdAt: 1_000, updatedAt: 1_000
        ))
        let e2 = try repo.addMealEntry(MealEntry(
            id: "b2", dateKey: "2026-12-20", mealType: .breakfast, foodItemId: nil,
            foodNameSnapshot: "全麦面包 2 片", servingGrams: 80, kcal: 200, proteinG: 8, carbsG: 36, fatG: 2.5,
            createdAt: 2_000, updatedAt: 2_000
        ))

        let copied = try repo.copyMealGroup(fromDateKey: "2026-12-20", mealType: .breakfast, toDateKey: "2026-12-21", nowMs: 10_000)
        #expect(copied.count == 2)
        #expect(Set(copied.map(\.id)).isDisjoint(with: [e1.id, e2.id]))
        #expect(copied.allSatisfy { $0.dateKey == "2026-12-21" && $0.mealType == .breakfast && $0.syncStatus == .pending })

        let yesterday = try repo.fetchMealEntries(dateKey: "2026-12-20")
        #expect(yesterday.count == 2)
    }

    @Test("One-tap water add and undo latest entry only")
    func testOneTapWaterAndUndoLatest() throws {
        let db = try AppDatabase.makeInMemory()
        let waterRepo = WaterRepository(db: db)

        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 250, loggedAt: 1_000)
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 500, loggedAt: 2_000)
        #expect(try waterRepo.dailyWaterTotalMl(dateKey: "2026-12-21") == 750)

        let undone = try waterRepo.undoLatestWater(dateKey: "2026-12-21", at: 3_000)
        #expect(undone?.amountMl == 500)
        #expect(try waterRepo.dailyWaterTotalMl(dateKey: "2026-12-21") == 250)
        #expect(try waterRepo.fetchWaterLogs(dateKey: "2026-12-21").count == 1)
    }

    @Test("saveCustomFood rejects overwriting an official seeded food ID so re-seeding cannot clobber it")
    func testSaveCustomFoodRejectsSeededFoodIDCollision() throws {
        let db = try AppDatabase.makeInMemory()
        let repo = NutritionRepository(db: db)

        try repo.upsertSeedFoods([
            FoodItem(
                id: "seed-food-rice", name: "白米饭", category: "主食",
                kcalPer100g: 116, proteinG: 2.6, carbsG: 25.9, fatG: 0.3,
                isFavorite: false, isCustom: false, createdAt: 1_000, updatedAt: 1_000, syncStatus: .synced
            )
        ])

        #expect(throws: SQLiteError.self) {
            _ = try repo.saveCustomFood(FoodItem(
                id: "seed-food-rice", name: "改写米饭", category: "主食",
                kcalPer100g: 200, proteinG: 5, carbsG: 40, fatG: 1,
                isFavorite: false, isCustom: true, createdAt: 2_000, updatedAt: 2_000
            ))
        }
    }
}
