import Foundation

public enum ExercisePR: Equatable, Sendable {
    case weighted(estimated1RMKg: Double, bestWeightKg: Double, reps: Int)
    case bodyweight(addedWeightKg: Double, maxReps: Int)
    case duration(maxSeconds: Int)
    case cardio(maxDistanceM: Double, maxDurationSeconds: Int)
}

public enum WorkoutMetricsCalculator {
    /// Total lifted volume (kg) across completed non-warmup sets.
    public static func sessionVolumeKg(sets: [WorkoutSet]) -> Double {
        sets.reduce(0.0) { partial, set in
            guard set.deletedAt == nil,
                  set.isCompleted,
                  set.setType != .warmup,
                  let weight = set.weightKg,
                  let reps = set.reps,
                  weight > 0,
                  reps > 0 else {
                return partial
            }
            return partial + (weight * Double(reps))
        }
    }

    /// Epley 1RM formula. Returns `weightKg` when `reps == 1`, and `0` for non-positive inputs.
    public static func estimated1RM(weightKg: Double, reps: Int) -> Double {
        guard weightKg > 0, reps > 0 else { return 0 }
        if reps == 1 { return weightKg }
        return weightKg * (1.0 + Double(reps) / 30.0)
    }

    /// Mode-aware personal record across completed non-warmup sets.
    public static func personalRecord(
        for exercise: Exercise,
        completedSets: [WorkoutSet]
    ) -> ExercisePR? {
        let eligible = completedSets.filter {
            $0.deletedAt == nil && $0.isCompleted && $0.setType != .warmup
        }
        guard !eligible.isEmpty else { return nil }

        switch exercise.trackingType {
        case .weightedReps:
            var best: (e1rm: Double, weight: Double, reps: Int)?
            for set in eligible {
                guard let w = set.weightKg, let r = set.reps, w > 0, r > 0 else { continue }
                let e1rm = estimated1RM(weightKg: w, reps: r)
                if let current = best {
                    if e1rm > current.e1rm || (e1rm == current.e1rm && w > current.weight) {
                        best = (e1rm, w, r)
                    }
                } else {
                    best = (e1rm, w, r)
                }
            }
            guard let best else { return nil }
            return .weighted(estimated1RMKg: best.e1rm, bestWeightKg: best.weight, reps: best.reps)

        case .bodyweightReps:
            var best: (addedWeight: Double, reps: Int)?
            for set in eligible {
                guard let reps = set.reps, reps > 0 else { continue }
                let added = max(0.0, set.weightKg ?? 0.0)
                if let current = best {
                    if added > current.addedWeight || (added == current.addedWeight && reps > current.reps) {
                        best = (added, reps)
                    }
                } else {
                    best = (added, reps)
                }
            }
            guard let best else { return nil }
            return .bodyweight(addedWeightKg: best.addedWeight, maxReps: best.reps)

        case .duration:
            let maxSec = eligible.compactMap(\.durationSec).filter { $0 > 0 }.max()
            guard let maxSec else { return nil }
            return .duration(maxSeconds: maxSec)

        case .cardio:
            let maxDist = eligible.compactMap(\.distanceM).filter { $0 > 0 }.max() ?? 0
            let maxDur = eligible.compactMap(\.durationSec).filter { $0 > 0 }.max() ?? 0
            guard maxDist > 0 || maxDur > 0 else { return nil }
            return .cardio(maxDistanceM: maxDist, maxDurationSeconds: maxDur)
        }
    }
}
