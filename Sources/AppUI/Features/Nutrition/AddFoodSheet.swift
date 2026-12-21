import SwiftUI
import CoreDomain

public struct AddFoodSheet: View {
    @Bindable public var store: AppStore
    public let mealType: MealType
    @Environment(\.dismiss) private var dismiss

    enum EntryMode: String, CaseIterable {
        case library = "食物库"
        case quick = "3秒快记"
        case custom = "自建食物"
    }

    @State private var mode: EntryMode = .library
    @State private var query: String = ""
    @State private var favoritesOnly: Bool = false
    @State private var selectedFood: FoodItem?
    @State private var grams: Double = 100

    // Quick calorie entry
    @State private var quickName: String = ""
    @State private var quickKcalText: String = ""
    @State private var quickProteinText: String = ""
    @State private var quickCarbsText: String = ""
    @State private var quickFatText: String = ""

    // Custom food creation
    @State private var customName: String = ""
    @State private var customKcalText: String = ""
    @State private var customProteinText: String = ""
    @State private var customCarbsText: String = ""
    @State private var customFatText: String = ""

    public init(store: AppStore, mealType: MealType) {
        self.store = store
        self.mealType = mealType
    }

    private var searchResults: [FoodItem] {
        _ = store.catalogRevision
        return (try? store.nutritionRepo.searchFoods(query: query, favoritesOnly: favoritesOnly, limit: 60)) ?? []
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("方式", selection: $mode) {
                    ForEach(EntryMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                switch mode {
                case .library:
                    libraryView
                case .quick:
                    quickEntryForm
                case .custom:
                    customFoodForm
                }
            }
            .navigationTitle("记录\(mealType.zhTitle)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private var libraryView: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("搜索 167 种中文食物（如 鸡胸肉 / 米饭）", text: $query)
                    .textFieldStyle(.roundedBorder)
                Button {
                    favoritesOnly.toggle()
                } label: {
                    Image(systemName: favoritesOnly ? "star.fill" : "star")
                        .foregroundStyle(favoritesOnly ? AppTheme.nutritionAmber : .secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)

            if let food = selectedFood {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(food.name)
                            .font(.headline)
                        Spacer()
                        Text("默认：\(food.defaultServingLabel) (\(Int(food.defaultServingG))g)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("克数 (g)")
                        TextField("100", value: $grams, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                        Spacer()
                        Text("\(Int((food.kcalPer100g * grams / 100.0).rounded())) kcal")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                    Button {
                        try? store.addFoodMeal(food: food, mealType: mealType, grams: grams)
                        dismiss()
                    } label: {
                        Text("确认记入\(mealType.zhTitle)")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .pulseCard()
                .padding(.horizontal)
            }

            List(searchResults) { food in
                HStack {
                    Button {
                        selectedFood = food
                        grams = food.defaultServingG
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(food.name)
                                .font(.subheadline.weight(.medium))
                            Text("\(food.category) · \(Int(food.kcalPer100g)) kcal/100g · 蛋白 \(String(format: "%.1f", food.proteinG))g")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        try? store.nutritionRepo.setFavorite(foodId: food.id, isFavorite: !food.isFavorite)
                        try? store.reloadAll()
                    } label: {
                        Image(systemName: food.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(food.isFavorite ? AppTheme.nutritionAmber : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
        }
    }

    private var quickEntryForm: some View {
        Form {
            Section("纯快速记热量（名称与营养素均可留空）") {
                TextField("名称（可选，如 外卖盖饭）", text: $quickName)
                TextField("热量 kcal（必填）", text: $quickKcalText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField("蛋白质 g（选填）", text: $quickProteinText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField("碳水 g（选填）", text: $quickCarbsText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField("脂肪 g（选填）", text: $quickFatText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            }
            Section {
                Button("立即记入\(mealType.zhTitle)") {
                    if let kcal = Double(quickKcalText.trimmingCharacters(in: .whitespaces)), kcal > 0 {
                        try? store.addQuickCalorieMeal(
                            name: quickName,
                            mealType: mealType,
                            kcal: kcal,
                            proteinG: Double(quickProteinText) ?? 0,
                            carbsG: Double(quickCarbsText) ?? 0,
                            fatG: Double(quickFatText) ?? 0
                        )
                        dismiss()
                    }
                }
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.coralAccent)
            }
        }
    }

    private var customFoodForm: some View {
        Form {
            Section("创建常用自定义食物（每 100g）") {
                TextField("食物名称（如 自制燕麦碗）", text: $customName)
                TextField("热量 kcal / 100g", text: $customKcalText)
                TextField("蛋白 g / 100g", text: $customProteinText)
                TextField("碳水 g / 100g", text: $customCarbsText)
                TextField("脂肪 g / 100g", text: $customFatText)
            }
            Section {
                Button("保存并记入\(mealType.zhTitle)") {
                    let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, let kcal = Double(customKcalText), kcal >= 0 else { return }
                    let nowMs = DateKey.nowUnixMs()
                    let food = FoodItem(
                        id: UUID().uuidString,
                        name: trimmed,
                        category: "自定义",
                        kcalPer100g: kcal,
                        proteinG: Double(customProteinText) ?? 0,
                        carbsG: Double(customCarbsText) ?? 0,
                        fatG: Double(customFatText) ?? 0,
                        defaultServingLabel: "100克",
                        defaultServingG: 100,
                        isFavorite: true,
                        isCustom: true,
                        createdAt: nowMs,
                        updatedAt: nowMs
                    )
                    if let saved = try? store.nutritionRepo.saveCustomFood(food) {
                        try? store.addFoodMeal(food: saved, mealType: mealType, grams: 100)
                        dismiss()
                    }
                }
                .fontWeight(.semibold)
                .foregroundStyle(AppTheme.coralAccent)
            }
        }
    }
}
