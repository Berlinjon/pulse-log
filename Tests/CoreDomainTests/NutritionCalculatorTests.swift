import Foundation
import Testing
@testable import CoreDomain

@Suite("NutritionCalculator Tests")
struct NutritionCalculatorTests {
    @Test("Mifflin-St Jeor computes accurate maintain, cut, and bulk targets")
    func testMifflinStJeorTargets() {
        let maintain = NutritionCalculator.recommendedTargets(
            sex: .male,
            age: 30,
            heightCm: 175,
            weightKg: 75,
            activity: .moderate,
            goal: .maintain
        )
        // BMR = 10*75 + 6.25*175 - 5*30 + 5 = 1698.75; * 1.55 = 2633.06 -> 2633
        #expect(maintain.dailyKcal == 2633)
        #expect(maintain.proteinG > 0)
        #expect(maintain.carbsG > 0)
        #expect(maintain.fatG > 0)

        let cut = NutritionCalculator.recommendedTargets(
            sex: .male,
            age: 30,
            heightCm: 175,
            weightKg: 75,
            activity: .moderate,
            goal: .cut
        )
        #expect(cut.dailyKcal == 2233)

        let bulk = NutritionCalculator.recommendedTargets(
            sex: .male,
            age: 30,
            heightCm: 175,
            weightKg: 75,
            activity: .moderate,
            goal: .bulk
        )
        #expect(bulk.dailyKcal == 2883)

        // Small female cut enforces 1200 kcal safety floor
        let floorCut = NutritionCalculator.recommendedTargets(
            sex: .female,
            age: 45,
            heightCm: 150,
            weightKg: 42,
            activity: .sedentary,
            goal: .cut
        )
        #expect(floorCut.dailyKcal == 1200)
    }

    @Test("Daily summary uses fixed target without exercise eat-back")
    func testDailySummaryUsesFixedTargetWithoutExerciseEatBack() {
        let profile = UserProfile.defaultProfile(nowMs: 1_000)
        #expect(profile.dailyKcalTarget == 2000)
        #expect(profile.dailyWaterMlTarget == 2000)
        #expect(profile.dailySleepMinTarget == 450)
        #expect(profile.defaultRestSec == 90)
        #expect(profile.unitSystem == "metric")

        let entries = [
            MealEntry(
                id: "m1",
                dateKey: "2026-12-21",
                mealType: .breakfast,
                foodItemId: nil,
                foodNameSnapshot: "燕麦牛奶",
                servingGrams: 300,
                kcal: 450,
                proteinG: 22,
                carbsG: 60,
                fatG: 12,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .pending
            ),
            MealEntry(
                id: "m2",
                dateKey: "2026-12-21",
                mealType: .lunch,
                foodItemId: "f1",
                foodNameSnapshot: "鸡胸肉米饭",
                servingGrams: 400,
                kcal: 1000,
                proteinG: 65,
                carbsG: 110,
                fatG: 20,
                createdAt: 2_000,
                updatedAt: 2_000,
                deletedAt: nil,
                syncStatus: .pending
            ),
        ]
        let water = [
            WaterLog(id: "w1", dateKey: "2026-12-21", amountMl: 250, loggedAt: 1_000, externalId: nil, createdAt: 1_000, updatedAt: 1_000, deletedAt: nil, syncStatus: .pending),
            WaterLog(id: "w2", dateKey: "2026-12-21", amountMl: 500, loggedAt: 2_000, externalId: nil, createdAt: 2_000, updatedAt: 2_000, deletedAt: nil, syncStatus: .pending),
        ]

        let summary = NutritionCalculator.dailySummary(entries: entries, waterLogs: water, profile: profile)
        #expect(summary.totalKcal == 1450)
        #expect(summary.targetKcal == 2000)
        #expect(summary.remainingKcal == 550)
        #expect(summary.totalProteinG == 87)
        #expect(summary.totalCarbsG == 170)
        #expect(summary.totalFatG == 32)
        #expect(summary.totalWaterMl == 750)
        #expect(summary.targetWaterMl == 2000)
    }
}
