import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase
@testable import MoveKitCatalog

@Suite("MoveKitCatalogLoader & StarterTemplates Tests")
struct MoveKitCatalogLoaderTests {
    @Test("Bundled catalog loads all 697 exercises with Chinese names, descriptions, and valid muscles")
    func testBundledCatalogLoadsAll697ExercisesWithChineseNamesAndDescriptions() throws {
        let loader = MoveKitCatalogLoader()
        let exercises = try loader.loadBundledExercises()

        #expect(exercises.count == 697)
        for ex in exercises {
            #expect(!ex.id.isEmpty)
            #expect(!ex.slug.isEmpty)
            #expect(!ex.nameZh.isEmpty)
            #expect(!ex.nameEn.isEmpty)
            #expect(!ex.descriptionZh.isEmpty)
            #expect(!ex.primaryMuscles.isEmpty)
        }

        let allMuscles = Set(exercises.flatMap { $0.primaryMuscles + $0.secondaryMuscles })
        #expect(allMuscles.count == MuscleGroup.allCases.count)
    }

    @Test("Release media policy never exposes previews.movekit.com URLs and DB stores no watermark URLs")
    func testReleaseMediaPolicyNeverExposesWatermarkPreviewURLs() throws {
        let db = try AppDatabase.makeInMemory()
        let loader = MoveKitCatalogLoader()
        let imported = try loader.seedIfNeeded(into: db)
        #expect(imported == 697)

        let exercises = try loader.loadBundledExercises()
        let provider = VectorAnatomyMediaProvider()
        for ex in exercises {
            #expect(provider.media(for: ex) == .vectorAnatomyOnly)
        }

        let leakCount: Int = try db.read { conn in
            try conn.queryScalarInt("""
                SELECT COUNT(*) FROM exercises
                WHERE name_zh LIKE '%previews.movekit.com%'
                   OR name_en LIKE '%previews.movekit.com%'
                   OR aliases_text LIKE '%previews.movekit.com%'
                   OR description_zh LIKE '%previews.movekit.com%';
            """) ?? -1
        }
        #expect(leakCount == 0)

        // Bundled Release resource JSON itself must not contain any watermarked previews.movekit.com URLs
        let resourceURL = try #require(MoveKitCatalogLoader.bundledExercisesResourceURL())
        let rawText = try String(contentsOf: resourceURL, encoding: .utf8)
        #expect(!rawText.contains("previews.movekit.com"))
    }

    @Test("Tracking type inference covers weighted, bodyweight, duration, and cardio modes including real MoveKit exercises")
    func testTrackingTypeInferenceCoversAllFourModes() throws {
        #expect(MoveKitCatalogLoader.inferTrackingType(equipment: ["Barbell", "Bench"], movementPatterns: ["Push"]) == .weightedReps)
        #expect(MoveKitCatalogLoader.inferTrackingType(equipment: ["Bodyweight"], movementPatterns: ["Push"]) == .bodyweightReps)
        #expect(MoveKitCatalogLoader.inferTrackingType(equipment: ["Bodyweight"], movementPatterns: ["Stretch"]) == .duration)
        #expect(MoveKitCatalogLoader.inferTrackingType(equipment: ["Bicycle"], movementPatterns: ["Cardio"]) == .cardio)

        // Real bundled MoveKit catalog spot checks
        let exercises = Dictionary(uniqueKeysWithValues: try MoveKitCatalogLoader().loadBundledExercises().map { ($0.slug, $0) })
        #expect(exercises["front-plank"]?.trackingType == .duration)
        #expect(exercises["wall-sit"]?.trackingType == .duration)
        #expect(exercises["band-assisted-pull-up"]?.trackingType == .bodyweightReps)
        #expect(exercises["barbell-bench-press"]?.trackingType == .weightedReps)
    }

    @Test("Idempotent catalog reseed preserves user custom exercises")
    func testIdempotentReseedPreservesCustomExercises() throws {
        let db = try AppDatabase.makeInMemory()
        let loader = MoveKitCatalogLoader()
        let exRepo = ExerciseRepository(db: db)

        let first = try loader.seedIfNeeded(into: db)
        #expect(first == 697)

        _ = try exRepo.createCustomExercise(Exercise(
            id: "custom-user-1",
            slug: "custom-zercher-squat",
            nameZh: "自定义泽奇深蹲",
            nameEn: "Custom Zercher Squat",
            aliases: ["泽奇深蹲"],
            descriptionZh: "用户自建动作",
            primaryMuscles: [.quadriceps, .glutes],
            secondaryMuscles: [.core],
            equipment: ["Barbell"],
            movementPatterns: ["Squat"],
            difficulty: "advanced",
            trackingType: .weightedReps,
            met: 6.5,
            isCustom: true,
            createdAt: 10_000,
            updatedAt: 10_000
        ))

        // Second call with same version is a no-op
        #expect(try loader.seedIfNeeded(into: db) == 0)

        // Forced re-seed (simulating catalog version upgrade) updates official rows without wiping custom exercise
        let reseeded = try loader.seedIfNeeded(into: db, force: true)
        #expect(reseeded == 697)
        #expect(try exRepo.countAll() == 698)
        #expect(try exRepo.fetchBySlug("custom-zercher-squat")?.isCustom == true)
    }

    @Test("Starter templates seed 3 Chinese plans referencing valid MoveKit exercises")
    func testStarterTemplatesReferenceValidMoveKitExercises() throws {
        let db = try AppDatabase.makeInMemory()
        let loader = MoveKitCatalogLoader()
        _ = try loader.seedIfNeeded(into: db)

        let seeder = StarterTemplatesSeeder()
        try seeder.seedStarterTemplatesIfNeeded(into: db)
        // Idempotent second call
        try seeder.seedStarterTemplatesIfNeeded(into: db)

        let workoutRepo = WorkoutRepository(db: db)
        let exRepo = ExerciseRepository(db: db)
        let templates = try workoutRepo.fetchTemplates()
        #expect(templates.count == 3)

        let names = Set(templates.map { $0.0.name })
        #expect(names == ["全身入门", "上下肢分化", "推拉腿"])

        for (template, items) in templates {
            #expect(template.syncStatus == .synced)
            #expect(items.count >= 4)
            for item in items {
                let ex = try exRepo.fetchById(item.exerciseId)
                #expect(ex != nil)
            }
        }

        // User edits a starter template; re-seeding must not overwrite user's customized template
        var edited = try #require(templates.first { $0.0.id == "starter-full-body" })
        edited.0.name = "我的全身计划"
        edited.0.syncStatus = .pending
        try workoutRepo.saveTemplate(edited.0, items: edited.1)

        try seeder.seedStarterTemplatesIfNeeded(into: db, force: true)
        let afterReseed = try workoutRepo.fetchTemplates()
        #expect(afterReseed.first { $0.0.id == "starter-full-body" }?.0.name == "我的全身计划")
    }
}
