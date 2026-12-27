import Foundation
import CoreDomain

/// Read-only bilingual overlay catalog for bundled MoveKit exercises, seeded foods, and starter templates.
/// Keeps SQLite schema untouched while providing instant English/Chinese localization on language switch.
public struct LocalizedCatalog: Sendable {
    public static let shared = LocalizedCatalog()

    public struct FoodOverlay: Sendable, Decodable, Equatable {
        public let name: String
        public let category: String
        public let defaultServingLabel: String
    }

    private struct ExerciseOverlayFile: Decodable {
        struct Entry: Decodable {
            let name: String?
            let description: String
        }
        let exercises: [String: Entry]
    }

    private struct FoodOverlayFile: Decodable {
        let foods: [String: FoodOverlay]
    }

    private static let categoryZhToEn: [String: String] = [
        "主食": "Staples",
        "肉蛋奶": "Meat, Eggs & Dairy",
        "豆制品": "Soy Products",
        "蔬菜": "Vegetables",
        "水果": "Fruits",
        "坚果油脂": "Nuts & Oils",
        "饮品补剂": "Drinks & Supplements",
        "常见餐食": "Common Meals",
        "自定义": "Custom",
    ]

    private static let starterTemplateZhToEn: [String: (zhName: String, enName: String, zhNotes: String, enNotes: String)] = [
        "starter-full-body": (
            zhName: "全身入门",
            enName: "Full Body Starter",
            zhNotes: "适合每周 3 练的新手复合动作全身计划",
            enNotes: "Beginner-friendly 3x/week compound full-body routine"
        ),
        "starter-upper-lower": (
            zhName: "上下肢分化",
            enName: "Upper / Lower Split",
            zhNotes: "经典上肢综合训练模板（可搭配下肢日交替）",
            enNotes: "Classic upper-body template to alternate with lower-body days"
        ),
        "starter-ppl": (
            zhName: "推拉腿",
            enName: "Push / Pull / Legs",
            zhNotes: "推拉腿经典分化精选动作组合",
            enNotes: "Curated compound lifts from the classic PPL split"
        ),
    ]

    public let exerciseDescriptionsEn: [String: String]
    public let foodsEn: [String: FoodOverlay]

    public init(bundle: Bundle? = nil) {
        let targetBundle = bundle ?? .module

        var loadedEx: [String: String] = [:]
        if let url = targetBundle.url(forResource: "en", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(ExerciseOverlayFile.self, from: data) {
            loadedEx.reserveCapacity(decoded.exercises.count)
            for (slug, entry) in decoded.exercises {
                loadedEx[slug] = entry.description
            }
        }
        self.exerciseDescriptionsEn = loadedEx

        var loadedFoods: [String: FoodOverlay] = [:]
        if let url = targetBundle.url(forResource: "foods_en", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(FoodOverlayFile.self, from: data) {
            loadedFoods = decoded.foods
        }
        self.foodsEn = loadedFoods
    }

    /// Returns the localized exercise description for the requested language.
    public func localizedDescription(
        for exercise: Exercise,
        language: AppLanguage = .current
    ) -> String {
        switch language {
        case .zhHans:
            return exercise.descriptionZh
        case .en:
            if let enDesc = exerciseDescriptionsEn[exercise.slug], !enDesc.isEmpty {
                return enDesc
            }
            return exercise.descriptionZh
        }
    }

    /// Returns the localized food name. Custom user foods always preserve their user-entered name.
    public func localizedName(
        for food: FoodItem,
        language: AppLanguage = .current
    ) -> String {
        guard language == .en, !food.isCustom else { return food.name }
        return foodsEn[food.id]?.name ?? food.name
    }

    /// Returns the localized food category.
    public func localizedCategory(
        for food: FoodItem,
        language: AppLanguage = .current
    ) -> String {
        guard language == .en else { return food.category }
        if !food.isCustom, let overlay = foodsEn[food.id] {
            return overlay.category
        }
        return localizedCategoryName(food.category, language: language)
    }

    /// Maps a raw (typically Chinese) category filter key to its localized display title.
    public func localizedCategoryName(
        _ rawCategory: String,
        language: AppLanguage = .current
    ) -> String {
        guard language == .en else { return rawCategory }
        return Self.categoryZhToEn[rawCategory] ?? rawCategory
    }

    /// Returns the localized default serving label (e.g. "1碗" -> "1 bowl", "100克" -> "100 g").
    public func localizedServingLabel(
        for food: FoodItem,
        language: AppLanguage = .current
    ) -> String {
        guard language == .en else { return food.defaultServingLabel }
        if !food.isCustom, let overlay = foodsEn[food.id] {
            return overlay.defaultServingLabel
        }
        if food.defaultServingLabel == "100克" {
            return "100 g"
        }
        return food.defaultServingLabel
    }

    /// Bilingual search match across both stored Chinese fields and English overlay fields.
    public func matchesSearch(food: FoodItem, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if food.name.lowercased().contains(q) || food.category.lowercased().contains(q) {
            return true
        }
        if let overlay = foodsEn[food.id] {
            if overlay.name.lowercased().contains(q) || overlay.category.lowercased().contains(q) {
                return true
            }
        }
        if let mappedCat = Self.categoryZhToEn[food.category], mappedCat.lowercased().contains(q) {
            return true
        }
        return false
    }

    /// Returns localized starter template name only if the user has not renamed the starter template.
    public func localizedTemplateName(
        for template: WorkoutTemplate,
        language: AppLanguage = .current
    ) -> String {
        guard language == .en, template.isStarter,
              let mapping = Self.starterTemplateZhToEn[template.id],
              template.name == mapping.zhName else {
            return template.name
        }
        return mapping.enName
    }

    /// Returns localized starter template notes only if the user has not edited the starter notes.
    public func localizedTemplateNotes(
        for template: WorkoutTemplate,
        language: AppLanguage = .current
    ) -> String? {
        guard language == .en, template.isStarter,
              let mapping = Self.starterTemplateZhToEn[template.id],
              template.notes == mapping.zhNotes else {
            return template.notes
        }
        return mapping.enNotes
    }
}
