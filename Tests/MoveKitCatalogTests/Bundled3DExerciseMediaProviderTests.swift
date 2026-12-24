import Foundation
import Testing
@testable import CoreDomain
@testable import MoveKitCatalog

@Suite("Bundled3DExerciseMediaProvider Tests")
struct Bundled3DExerciseMediaProviderTests {

    @Test("All 100 mapped MoveKit slugs resolve to valid bundled 3D entries and unbundled/custom fall back cleanly")
    func resolvesAll100CuratedExercisesAndFallsBack() throws {
        let loader = MoveKitCatalogLoader()
        let exercises = try loader.loadBundledExercises()
        let bySlug = Dictionary(uniqueKeysWithValues: exercises.map { ($0.slug, $0) })

        // Locate the vendored Exercise3DData folder in the repository root.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MoveKitCatalogTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        let dataFolder = repoRoot.appendingPathComponent("App/Resources/Exercise3DData", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: dataFolder.appendingPathComponent("catalog.json").path))

        let provider = Bundled3DExerciseMediaProvider(dataFolderURL: dataFolder)
        #expect(provider.availableExerciseCount == 100)

        var resolvedCount = 0
        for ex in exercises {
            if case .local3DModel = provider.media(for: ex) {
                resolvedCount += 1
            }
        }
        #expect(resolvedCount == 100)

        // Verify the 3 approved slug-diff overrides explicitly.
        let expectedOverrides: [(String, String)] = [
            ("front-plank", "front-plank-on-elbows"),
            ("parralel-bar-dips", "parallel-bar-dips"),
            ("machine-face-pulls", "cable-rope-face-pulls"),
        ]
        for (mkSlug, expected3DId) in expectedOverrides {
            let ex = try #require(bySlug[mkSlug], "Expected MoveKit slug \(mkSlug)")
            guard case let .local3DModel(id, folder) = provider.media(for: ex) else {
                Issue.record("Expected local3DModel for \(mkSlug)")
                continue
            }
            #expect(id == expected3DId)
            #expect(folder == dataFolder)
        }

        // Custom exercise must never resolve to a 3D model.
        let custom = Exercise(
            id: "custom-1",
            slug: "barbell-squat",
            nameZh: "自定义深蹲",
            nameEn: "Custom Squat",
            aliases: [],
            descriptionZh: "",
            primaryMuscles: [.quadriceps],
            secondaryMuscles: [],
            equipment: ["Barbell"],
            movementPatterns: ["Squat"],
            difficulty: "intermediate",
            trackingType: .weightedReps,
            met: 5.0,
            isCustom: true,
            createdAt: 0,
            updatedAt: 0,
            deletedAt: nil,
            syncStatus: .pending
        )
        #expect(provider.media(for: custom) == .vectorAnatomyOnly)
    }
}
