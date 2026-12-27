import SwiftUI
import CoreDomain
import MoveKitCatalog

public struct AddFoodSheet: View {
    @Bindable public var store: AppStore
    public let mealType: MealType
    @Environment(\.dismiss) private var dismiss

    enum EntryMode: String, CaseIterable {
        case library
        case quick
        case custom

        var title: String {
            switch self {
            case .library: return L10n.t("add_food.mode.library")
            case .quick: return L10n.t("add_food.mode.quick")
            case .custom: return L10n.t("add_food.mode.custom")
            }
        }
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
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return (try? store.nutritionRepo.searchFoods(query: "", favoritesOnly: favoritesOnly, limit: 60)) ?? []
        }
        let all = (try? store.nutritionRepo.searchFoods(query: "", favoritesOnly: favoritesOnly, limit: 500)) ?? []
        return Array(all.filter { LocalizedCatalog.shared.matchesSearch(food: $0, query: trimmed) }.prefix(60))
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker(L10n.t("add_food.mode_picker"), selection: $mode) {
                    ForEach(EntryMode.allCases, id: \.self) { m in
                        Text(m.title).tag(m)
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
            .navigationTitle(L10n.f("add_food.title", mealType.localizedTitle))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.close")) { dismiss() }
                }
            }
        }
    }

    private var libraryView: some View {
        VStack(spacing: 8) {
            HStack {
                TextField(L10n.t("add_food.search_placeholder"), text: $query)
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
                        Text(LocalizedCatalog.shared.localizedName(for: food))
                            .font(.headline)
                        Spacer()
                        Text(L10n.f("add_food.default_serving", LocalizedCatalog.shared.localizedServingLabel(for: food), Int(food.defaultServingG)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(L10n.t("add_food.grams_label"))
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
                        Text(L10n.f("add_food.confirm_log", mealType.localizedTitle))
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
                            Text(LocalizedCatalog.shared.localizedName(for: food))
                                .font(.subheadline.weight(.medium))
                            Text(L10n.f("add_food.item_meta", LocalizedCatalog.shared.localizedCategory(for: food), Int(food.kcalPer100g), food.proteinG))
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
            Section(L10n.t("add_food.quick.section")) {
                TextField(L10n.t("add_food.quick.name_placeholder"), text: $quickName)
                TextField(L10n.t("add_food.quick.kcal_placeholder"), text: $quickKcalText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField(L10n.t("add_food.quick.protein_placeholder"), text: $quickProteinText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField(L10n.t("add_food.quick.carbs_placeholder"), text: $quickCarbsText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                TextField(L10n.t("add_food.quick.fat_placeholder"), text: $quickFatText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
            }
            Section {
                Button(L10n.f("add_food.quick.submit", mealType.localizedTitle)) {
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
            Section(L10n.t("add_food.custom.section")) {
                TextField(L10n.t("add_food.custom.name_placeholder"), text: $customName)
                TextField(L10n.t("add_food.custom.kcal_placeholder"), text: $customKcalText)
                TextField(L10n.t("add_food.custom.protein_placeholder"), text: $customProteinText)
                TextField(L10n.t("add_food.custom.carbs_placeholder"), text: $customCarbsText)
                TextField(L10n.t("add_food.custom.fat_placeholder"), text: $customFatText)
            }
            Section {
                Button(L10n.f("add_food.custom.submit", mealType.localizedTitle)) {
                    let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, let kcal = Double(customKcalText), kcal >= 0 else { return }
                    let nowMs = DateKey.nowUnixMs()
                    let food = FoodItem(
                        id: UUID().uuidString,
                        name: trimmed,
                        category: L10n.t("add_food.custom.category"),
                        kcalPer100g: kcal,
                        proteinG: Double(customProteinText) ?? 0,
                        carbsG: Double(customCarbsText) ?? 0,
                        fatG: Double(customFatText) ?? 0,
                        defaultServingLabel: L10n.t("add_food.custom.default_serving"),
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
