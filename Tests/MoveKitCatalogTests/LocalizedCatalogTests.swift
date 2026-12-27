import Testing
import Foundation
@testable import CoreDomain
@testable import MoveKitCatalog

@Suite("MoveKitCatalog English Localization")
struct LocalizedCatalogTests {
    @Test("Covers all 697 bundled exercises with non-empty English descriptions")
    func coversAllBundledExercises() throws {
        let loader = MoveKitCatalogLoader()
        let exercises = try loader.loadBundledExercises()
        let catalog = LocalizedCatalog.shared

        #expect(exercises.count == 697)
        for ex in exercises {
            let descEn = catalog.localizedDescription(for: ex, language: .en)
            #expect(!descEn.isEmpty, "Missing English description for \(ex.slug)")
            #expect(descEn != ex.descriptionZh || ex.descriptionZh.isEmpty)
        }
    }

    @Test("Covers all 167 seeded foods with English names, categories, and serving labels")
    func coversAllSeededFoods() throws {
        let seeder = FoodCatalogSeeder()
        let foods = try seeder.loadBundledFoods()
        let catalog = LocalizedCatalog.shared

        #expect(foods.count == 167)
        for food in foods {
            let nameEn = catalog.localizedName(for: food, language: .en)
            let catEn = catalog.localizedCategory(for: food, language: .en)
            let servingEn = catalog.localizedServingLabel(for: food, language: .en)
            #expect(!nameEn.isEmpty)
            #expect(!catEn.isEmpty)
            #expect(!servingEn.isEmpty)
            #expect(nameEn != food.name)
        }
    }

    @Test("Preserves custom foods and user-renamed starter templates")
    func preservesCustomUserData() {
        let catalog = LocalizedCatalog.shared

        let customFood = FoodItem(
            id: "seed-food-rice-cooked",
            name: "我的特制鸡胸肉饭",
            category: "自定义",
            kcalPer100g: 150,
            proteinG: 20,
            carbsG: 15,
            fatG: 2,
            defaultServingLabel: "100克",
            defaultServingG: 100,
            isFavorite: false,
            isCustom: true,
            createdAt: 0,
            updatedAt: 0
        )
        #expect(catalog.localizedName(for: customFood, language: .en) == "我的特制鸡胸肉饭")
        #expect(catalog.localizedCategory(for: customFood, language: .en) == "Custom")
        #expect(catalog.localizedServingLabel(for: customFood, language: .en) == "100 g")

        let untouchedStarter = WorkoutTemplate(
            id: "starter-full-body",
            name: "全身入门",
            notes: "适合每周 3 练的新手复合动作全身计划",
            isStarter: true,
            createdAt: 0,
            updatedAt: 0
        )
        #expect(catalog.localizedTemplateName(for: untouchedStarter, language: .en) == "Full Body Starter")
        #expect(catalog.localizedTemplateNotes(for: untouchedStarter, language: .en)?.contains("3x/week") == true)

        let renamedStarter = WorkoutTemplate(
            id: "starter-full-body",
            name: "My Custom Full Body",
            notes: "Personal notes",
            isStarter: true,
            createdAt: 0,
            updatedAt: 0
        )
        #expect(catalog.localizedTemplateName(for: renamedStarter, language: .en) == "My Custom Full Body")
        #expect(catalog.localizedTemplateNotes(for: renamedStarter, language: .en) == "Personal notes")
    }

    @Test("Supports bilingual food search across Chinese and English terms")
    func bilingualFoodSearch() throws {
        let seeder = FoodCatalogSeeder()
        let foods = try seeder.loadBundledFoods()
        let catalog = LocalizedCatalog.shared

        let chickenMatches = foods.filter { catalog.matchesSearch(food: $0, query: "chicken") }
        #expect(!chickenMatches.isEmpty)

        let chineseMatches = foods.filter { catalog.matchesSearch(food: $0, query: "鸡胸肉") }
        #expect(!chineseMatches.isEmpty)
    }
}
