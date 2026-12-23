import Foundation
import Testing
import CoreDomain
import MoveKitCatalog

@Suite("FreeExerciseDBMediaProvider Tests")
struct FreeExerciseDBMediaProviderTests {
    @Test("Resolves curated core exercises to two public-domain jsDelivr image URLs without watermarked hosts")
    func testResolvesCoreExercisesToPublicDomainImages() {
        let provider = FreeExerciseDBMediaProvider()
        #expect(provider.mappedExerciseCount >= 250)

        let bench = Exercise(
            id: "ex-bench", slug: "barbell-bench-press",
            nameZh: "杠铃卧推", nameEn: "Barbell Bench Press",
            aliases: [], descriptionZh: "",
            primaryMuscles: [.chest], secondaryMuscles: [.triceps],
            equipment: ["Barbell"], movementPatterns: [], difficulty: "intermediate",
            trackingType: .weightedReps, met: 6.0, isCustom: false,
            createdAt: 0, updatedAt: 0
        )
        let asset = provider.media(for: bench)
        guard case let .remoteImageSequence(urls) = asset else {
            Issue.record("Expected remoteImageSequence for barbell-bench-press, got \(asset)")
            return
        }
        #expect(urls.count == 2)
        for url in urls {
            #expect(url.host == "cdn.jsdelivr.net")
            #expect(!url.absoluteString.contains("previews.movekit.com"))
        }

        // Custom exercises always fall back to .vectorAnatomyOnly
        let custom = Exercise(
            id: "ex-custom", slug: "barbell-bench-press",
            nameZh: "自定义卧推", nameEn: "Custom Bench",
            aliases: [], descriptionZh: "",
            primaryMuscles: [.chest], secondaryMuscles: [],
            equipment: ["Barbell"], movementPatterns: [], difficulty: "intermediate",
            trackingType: .weightedReps, met: 5.0, isCustom: true,
            createdAt: 0, updatedAt: 0
        )
        #expect(provider.media(for: custom) == .vectorAnatomyOnly)
    }
}
