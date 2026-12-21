import Foundation

public struct MuscleHeatScore: Equatable, Sendable {
    public let muscle: MuscleGroup
    public let effectiveSets: Double
    public let heatLevel: Int

    public init(muscle: MuscleGroup, effectiveSets: Double) {
        self.muscle = muscle
        self.effectiveSets = effectiveSets
        self.heatLevel = MuscleHeatScore.level(for: effectiveSets)
    }

    /// Maps 7-day effective working sets to 0..4 heatmap intensity levels.
    public static func level(for effectiveSets: Double) -> Int {
        switch effectiveSets {
        case ..<0.0001: return 0
        case ..<3.0: return 1
        case ..<6.0: return 2
        case ..<10.0: return 3
        default: return 4
        }
    }
}

public enum MuscleHeatmapCalculator {
    /// Computes 7-day muscle fatigue heatmap scores across all 16 canonical muscles.
    /// Primary muscle = 1.0 credit per completed working set; secondary muscle = 0.5 credit.
    /// Warmup, incomplete, and soft-deleted sets are excluded.
    public static func compute7DayScores(
        sets: [(WorkoutSet, Exercise)]
    ) -> [MuscleGroup: MuscleHeatScore] {
        var totals: [MuscleGroup: Double] = Dictionary(
            uniqueKeysWithValues: MuscleGroup.allCases.map { ($0, 0.0) }
        )

        for (set, exercise) in sets {
            guard set.deletedAt == nil,
                  set.isCompleted,
                  set.setType != .warmup else {
                continue
            }
            for muscle in exercise.primaryMuscles {
                totals[muscle, default: 0.0] += 1.0
            }
            for muscle in exercise.secondaryMuscles {
                totals[muscle, default: 0.0] += 0.5
            }
        }

        return Dictionary(uniqueKeysWithValues: MuscleGroup.allCases.map { muscle in
            (muscle, MuscleHeatScore(muscle: muscle, effectiveSets: totals[muscle, default: 0.0]))
        })
    }
}
