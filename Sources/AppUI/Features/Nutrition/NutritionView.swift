import SwiftUI
import CoreDomain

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
        .alert("自定义饮水量 (ml)", isPresented: $showCustomWaterAlert) {
            TextField("例如 350", text: $customWaterMlText)
            Button("取消", role: .cancel) {}
            Button("记录") {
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
            Text(store.selectedDateKey == DateKey.from(Date()) ? "今天 · \(store.selectedDateKey)" : store.selectedDateKey)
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
                Text("已摄入 \(daySummary.totalKcal) / \(daySummary.targetKcal) kcal")
                    .font(.headline.monospacedDigit())
                Spacer()
                Text("剩 \(daySummary.remainingKcal) kcal")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(daySummary.remainingKcal >= 0 ? AppTheme.nutritionGreen : AppTheme.coralAccent)
            }
            HStack(spacing: 12) {
                MacroProgressBar(label: "蛋白", current: daySummary.totalProteinG, target: store.userProfile.proteinTargetG, color: AppTheme.coralAccent)
                MacroProgressBar(label: "碳水", current: daySummary.totalCarbsG, target: store.userProfile.carbsTargetG, color: AppTheme.nutritionAmber)
                MacroProgressBar(label: "脂肪", current: daySummary.totalFatG, target: store.userProfile.fatTargetG, color: AppTheme.nutritionGreen)
            }
        }
        .pulseCard()
    }

    private func mealSectionCard(_ mealType: MealType) -> some View {
        let items = store.selectedDayMeals.filter { $0.mealType == mealType }
        let mealKcal = Int(items.reduce(0.0) { $0 + $1.kcal }.rounded())

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(mealType.zhTitle)
                    .font(.headline)
                Text("\(mealKcal) kcal")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()

                Button("复制昨日") {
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
                Text("暂无记录，点击 + 添加或复制昨日同餐")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.foodNameSnapshot)
                                .font(.subheadline.weight(.medium))
                            Text(String(format: "蛋白 %.0fg · 碳水 %.0fg · 脂肪 %.0fg", entry.proteinG, entry.carbsG, entry.fatG))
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
                Label("当日饮水明细", systemImage: "drop.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.waterBlue)
                Spacer()
                Text("\(daySummary.totalWaterMl) ml")
                    .font(.subheadline.bold().monospacedDigit())
                Button("自定义") {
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
                Text("今日暂无饮水记录")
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
        switch self {
        case .breakfast: return "早餐"
        case .lunch: return "午餐"
        case .dinner: return "晚餐"
        case .snack: return "加餐"
        }
    }
}
