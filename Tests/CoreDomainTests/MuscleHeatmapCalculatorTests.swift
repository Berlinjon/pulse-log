import Foundation
import Testing
@testable import CoreDomain

@Suite("MuscleHeatmapCalculator Tests")
struct MuscleHeatmapCalculatorTests {
    @Test("7-day score weights primary 1.0, secondary 0.5, and ignores warmups/incomplete sets")
    func testSevenDayScoreWeightsPrimaryAndSecondaryAndIgnoresWarmups() {
        let bench = Exercise(
            id: "bench",
            slug: "barbell-bench-press",
            nameZh: "杠铃卧推",
            nameEn: "Barbell Bench Press",
            aliases: [],
            descriptionZh: "经典推胸动作",
            primaryMuscles: [.chest],
            secondaryMuscles: [.triceps, .shoulders],
            equipment: ["Barbell"],
            movementPatterns: ["Push"],
            difficulty: "intermediate",
            trackingType: .weightedReps,
            met: 6.0,
            isCustom: false,
            createdAt: 1_000,
            updatedAt: 1_000,
            deletedAt: nil,
            syncStatus: .synced
        )

        func makeSet(_ type: SetType, completed: Bool = true) -> WorkoutSet {
            WorkoutSet(
                id: UUID().uuidString,
                sessionId: "s1",
                exerciseId: bench.id,
                orderIndex: 0,
                setNumber: 1,
                setType: type,
                weightKg: 80,
                reps: 8,
                durationSec: nil,
                distanceM: nil,
                rpe: nil,
                isCompleted: completed,
                createdAt: 1_000,
                updatedAt: 1_000,
                deletedAt: nil,
                syncStatus: .pending
            )
        }

        let input: [(WorkoutSet, Exercise)] = [
            (makeSet(.warmup), bench),
            (makeSet(.working), bench),
            (makeSet(.working), bench),
            (makeSet(.working, completed: false), bench),
        ]

        let scores = MuscleHeatmapCalculator.compute7DayScores(sets: input)

        #expect(scores.count == MuscleGroup.allCases.count)
        #expect(scores[.chest]?.effectiveSets == 2.0)
        #expect(scores[.chest]?.heatLevel == 1)
        #expect(scores[.triceps]?.effectiveSets == 1.0)
        #expect(scores[.triceps]?.heatLevel == 1)
        #expect(scores[.shoulders]?.effectiveSets == 1.0)
        #expect(scores[.calves]?.effectiveSets == 0.0)
        #expect(scores[.calves]?.heatLevel == 0)

        // Heat level thresholds: 0 -> 0, >0..<3 -> 1, 3..<6 -> 2, 6..<10 -> 3, >=10 -> 4
        #expect(MuscleHeatScore.level(for: 0.0) == 0)
        #expect(MuscleHeatScore.level(for: 2.5) == 1)
        #expect(MuscleHeatScore.level(for: 3.0) == 2)
        #expect(MuscleHeatScore.level(for: 6.0) == 3)
        #expect(MuscleHeatScore.level(for: 10.0) == 4)
    }
}
