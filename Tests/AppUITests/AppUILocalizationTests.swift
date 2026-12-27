import Testing
import CoreDomain
@testable import AppUI

@Suite("AppUI Localization")
struct AppUILocalizationTests {
    @Test("MealType, ExerciseTrackingType, and ExercisePR localize cleanly in zh-Hans and en")
    func domainUIExtensionsLocalize() {
        #expect(MealType.breakfast.localizedTitle(for: .zhHans) == "早餐")
        #expect(MealType.breakfast.localizedTitle(for: .en) == "Breakfast")
        #expect(MealType.snack.localizedTitle(for: .en) == "Snack")

        #expect(ExerciseTrackingType.weightedReps.localizedLabel(for: .zhHans) == "负重次数")
        #expect(ExerciseTrackingType.weightedReps.localizedLabel(for: .en) == "Weighted Reps")
        #expect(ExerciseTrackingType.duration.localizedLabel(for: .en) == "Duration")

        let weightedPR = ExercisePR.weighted(estimated1RMKg: 100.0, bestWeightKg: 80.0, reps: 8)
        #expect(weightedPR.localizedSummary(for: .zhHans).contains("估算 1RM"))
        #expect(weightedPR.localizedSummary(for: .en).contains("Est. 1RM"))

        let durationPR = ExercisePR.duration(maxSeconds: 90)
        #expect(durationPR.localizedSummary(for: .en) == "Best hold: 90 s")
    }

    @Test("Settings Language keys resolve cleanly in both languages")
    func settingsLanguageKeysResolve() {
        #expect(L10n.t("settings.language.row", language: .zhHans) == "语言")
        #expect(L10n.t("settings.language.row", language: .en) == "Language")
        #expect(L10n.t("tab.today", language: .zhHans) == "今日")
        #expect(L10n.t("tab.today", language: .en) == "Today")
        #expect(L10n.t("tab.workout", language: .en) == "Workout")
        #expect(L10n.t("tab.nutrition", language: .en) == "Nutrition")
        #expect(L10n.t("tab.trends", language: .en) == "Trends")
    }
}
