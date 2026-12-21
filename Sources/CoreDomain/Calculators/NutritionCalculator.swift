import Foundation

public struct NutritionTargets: Equatable, Sendable {
    public let bmrKcal: Int
    public let tdeeKcal: Int
    public let dailyKcal: Int
    public let proteinG: Int
    public let carbsG: Int
    public let fatG: Int

    public init(
        bmrKcal: Int,
        tdeeKcal: Int,
        dailyKcal: Int,
        proteinG: Int,
        carbsG: Int,
        fatG: Int
    ) {
        self.bmrKcal = bmrKcal
        self.tdeeKcal = tdeeKcal
        self.dailyKcal = dailyKcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
    }
}

public struct DailyNutritionSummary: Equatable, Sendable {
    public let totalKcal: Int
    public let targetKcal: Int
    public let remainingKcal: Int
    public let totalProteinG: Int
    public let totalCarbsG: Int
    public let totalFatG: Int
    public let totalWaterMl: Int
    public let targetWaterMl: Int

    public init(
        totalKcal: Int,
        targetKcal: Int,
        remainingKcal: Int,
        totalProteinG: Int,
        totalCarbsG: Int,
        totalFatG: Int,
        totalWaterMl: Int,
        targetWaterMl: Int
    ) {
        self.totalKcal = totalKcal
        self.targetKcal = targetKcal
        self.remainingKcal = remainingKcal
        self.totalProteinG = totalProteinG
        self.totalCarbsG = totalCarbsG
        self.totalFatG = totalFatG
        self.totalWaterMl = totalWaterMl
        self.targetWaterMl = targetWaterMl
    }
}

public enum NutritionCalculator {
    /// Mifflin-St Jeor BMR & TDEE fixed daily target calculator.
    /// Safety floor of 1200 kcal for cut targets.
    public static func recommendedTargets(
        sex: BiologicalSex,
        age: Int,
        heightCm: Double,
        weightKg: Double,
        activity: ActivityLevel,
        goal: GoalType
    ) -> NutritionTargets {
        let sexOffset: Double = (sex == .male) ? 5.0 : -161.0
        let bmr = (10.0 * weightKg) + (6.25 * heightCm) - (5.0 * Double(age)) + sexOffset
        let tdee = bmr * activity.tdeeMultiplier

        let adjusted: Double
        switch goal {
        case .cut:
            adjusted = max(1200.0, tdee - 400.0)
        case .maintain:
            adjusted = tdee
        case .bulk:
            adjusted = tdee + 250.0
        }

        let dailyKcal = Int(adjusted.rounded())
        // Balanced fitness macro split: 30% protein (4 kcal/g), 25% fat (9 kcal/g), 45% carbs (4 kcal/g)
        let proteinG = Int((Double(dailyKcal) * 0.30 / 4.0).rounded())
        let fatG = Int((Double(dailyKcal) * 0.25 / 9.0).rounded())
        let remainingForCarbs = max(0, dailyKcal - (proteinG * 4) - (fatG * 9))
        let carbsG = Int((Double(remainingForCarbs) / 4.0).rounded())

        return NutritionTargets(
            bmrKcal: Int(bmr.rounded()),
            tdeeKcal: Int(tdee.rounded()),
            dailyKcal: dailyKcal,
            proteinG: proteinG,
            carbsG: carbsG,
            fatG: fatG
        )
    }

    /// Fixed-target daily intake & water summary (does not add external exercise calories back).
    public static func dailySummary(
        entries: [MealEntry],
        waterLogs: [WaterLog],
        profile: UserProfile
    ) -> DailyNutritionSummary {
        let activeEntries = entries.filter { $0.deletedAt == nil }
        let activeWater = waterLogs.filter { $0.deletedAt == nil }

        let totalKcal = Int(activeEntries.reduce(0.0) { $0 + $1.kcal }.rounded())
        let totalProtein = Int(activeEntries.reduce(0.0) { $0 + $1.proteinG }.rounded())
        let totalCarbs = Int(activeEntries.reduce(0.0) { $0 + $1.carbsG }.rounded())
        let totalFat = Int(activeEntries.reduce(0.0) { $0 + $1.fatG }.rounded())
        let totalWater = activeWater.reduce(0) { $0 + $1.amountMl }

        return DailyNutritionSummary(
            totalKcal: totalKcal,
            targetKcal: profile.dailyKcalTarget,
            remainingKcal: profile.dailyKcalTarget - totalKcal,
            totalProteinG: totalProtein,
            totalCarbsG: totalCarbs,
            totalFatG: totalFat,
            totalWaterMl: totalWater,
            targetWaterMl: profile.dailyWaterMlTarget
        )
    }
}
