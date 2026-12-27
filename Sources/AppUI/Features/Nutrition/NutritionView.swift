import SwiftUI
import CoreDomain
import MoveKitCatalog

public struct NutritionView: View {
    @Bindable public var store: AppStore
    @State private var addFoodMealType: MealType?
    @State private var customWaterMlText: String = ""
    @State private var showCustomWaterAlert = false

    public init(store: AppStore) {
        self.store = store
    }

    private var daySummary: DailyNutritionSummary {
        NutritionCalculator.dailySummary(
            entries: store.selectedDayMeals,
            waterLogs: store.selectedDayWaterLogs,
            profile: store.userProfile
        )
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                dateSwitcher
                daySummaryBanner

                ForEach(MealType.allCases, id: \.self) { mealType in
                    mealSectionCard(mealType)
                }

                waterTimelineCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(AppTheme.pageBackground)
        .sheet(item: $addFoodMealType) { mealType in
            AddFoodSheet(store: store, mealType: mealType)
        }
        .alert(L10n.t("nutrition.custom_water.title"), isPresented: $showCustomWaterAlert) {
            TextField(L10n.t("nutrition.custom_water.placeholder"), text: $customWaterMlText)
            Button(L10n.t("common.cancel"), role: .cancel) {}
            Button(L10n.t("common.log")) {
                if let ml = Int(customWaterMlText.trimmingCharacters(in: .whitespaces)), ml > 0 {
                    try? store.addQuickWater(ml, dateKey: store.selectedDateKey)
                }
                customWaterMlText = ""
            }
        }
    }

    private var dateSwitcher: some View {
        HStack {
            Button {
                store.selectedDateKey = AppStore.previousDateKey(before: store.selectedDateKey)
                try? store.reloadAll()
            } label: {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Spacer()
            Text(store.selectedDateKey == DateKey.from(Date()) ? L10n.f("nutrition.date.today", store.selectedDateKey) : store.selectedDateKey)
                .font(.headline.monospacedDigit())
            Spacer()

            Button {
                store.selectedDateKey = AppStore.nextDateKey(after: store.selectedDateKey)
                try? store.reloadAll()
            } label: {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .pulseCard()
    }

    private var daySummaryBanner: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L10n.f("nutrition.intake_progress", daySummary.totalKcal, daySummary.targetKcal))
                    .font(.headline.monospacedDigit())
                Spacer()
                Text(L10n.f("nutrition.remaining_kcal", daySummary.remainingKcal))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(daySummary.remainingKcal >= 0 ? AppTheme.nutritionGreen : AppTheme.coralAccent)
            }
            HStack(spacing: 12) {
                MacroProgressBar(label: L10n.t("macro.protein"), current: daySummary.totalProteinG, target: store.userProfile.proteinTargetG, color: AppTheme.coralAccent)
                MacroProgressBar(label: L10n.t("macro.carbs"), current: daySummary.totalCarbsG, target: store.userProfile.carbsTargetG, color: AppTheme.nutritionAmber)
                MacroProgressBar(label: L10n.t("macro.fat"), current: daySummary.totalFatG, target: store.userProfile.fatTargetG, color: AppTheme.nutritionGreen)
            }
        }
        .pulseCard()
    }

    private func displayName(for entry: MealEntry) -> String {
        if AppLanguage.current == .en,
           let fid = entry.foodItemId,
           let overlay = LocalizedCatalog.shared.foodsEn[fid] {
            return overlay.name
        }
        return entry.foodNameSnapshot
    }

    private func mealSectionCard(_ mealType: MealType) -> some View {
        let items = store.selectedDayMeals.filter { $0.mealType == mealType }
        let mealKcal = Int(items.reduce(0.0) { $0 + $1.kcal }.rounded())

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(mealType.localizedTitle)
                    .font(.headline)
                Text("\(mealKcal) kcal")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()

                Button(L10n.t("nutrition.copy_yesterday")) {
                    _ = try? store.copyPreviousDayMeal(mealType: mealType, toDateKey: store.selectedDateKey)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(AppTheme.subtleFill)
                .clipShape(Capsule())
                .buttonStyle(.plain)

                Button {
                    addFoodMealType = mealType
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.coralAccent)
                }
                .buttonStyle(.plain)
            }

            if items.isEmpty {
                Text(L10n.t("nutrition.empty_meal"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName(for: entry))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.f("nutrition.macro_line", entry.proteinG, entry.carbsG, entry.fatG))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Int(entry.kcal.rounded())) kcal")
                            .font(.subheadline.monospacedDigit())
                        Button {
                            try? store.deleteMealEntry(id: entry.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .pulseCard()
    }

    private var waterTimelineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.t("nutrition.water_card.title"), systemImage: "drop.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.waterBlue)
                Spacer()
                Text("\(daySummary.totalWaterMl) ml")
                    .font(.subheadline.bold().monospacedDigit())
                Button(L10n.t("common.custom")) {
                    showCustomWaterAlert = true
                }
                .font(.caption)
            }

            HStack(spacing: 8) {
                ForEach([200, 250, 500], id: \.self) { ml in
                    Button("+\(ml)ml") {
                        try? store.addQuickWater(ml, dateKey: store.selectedDateKey)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.waterBlue.opacity(0.14))
                    .foregroundStyle(AppTheme.waterBlue)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
            }

            if store.selectedDayWaterLogs.isEmpty {
                Text(L10n.t("nutrition.water_card.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.selectedDayWaterLogs) { log in
                    HStack {
                        Text("\(log.amountMl) ml")
                            .font(.subheadline.monospacedDigit())
                        Spacer()
                        Button {
                            try? store.deleteWaterLog(id: log.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .pulseCard()
    }
}

extension MealType: Identifiable {
    public var id: String { rawValue }

    public var zhTitle: String {
        localizedTitle(for: .zhHans)
    }

    public var localizedTitle: String {
        localizedTitle(for: .current)
    }

    public func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .breakfast: return L10n.t("meal.breakfast", language: language)
        case .lunch: return L10n.t("meal.lunch", language: language)
        case .dinner: return L10n.t("meal.dinner", language: language)
        case .snack: return L10n.t("meal.snack", language: language)
        }
    }
}
