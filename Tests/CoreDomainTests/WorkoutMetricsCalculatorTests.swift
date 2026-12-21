import Foundation
import Testing
@testable import CoreDomain

@Suite("WorkoutMetricsCalculator Tests")
struct WorkoutMetricsCalculatorTests {
    private func makeSet(
        setType: SetType = .working,
        weightKg: Double? = nil,
        reps: Int? = nil,
        durationSec: Int? = nil,
        distanceM: Double? = nil,
        isCompleted: Bool = true
    ) -> WorkoutSet {
        WorkoutSet(
            id: UUID().uuidString,
            sessionId: "sess-1",
            exerciseId: "ex-1",
            orderIndex: 0,
            setNumber: 1,
            setType: setType,
            weightKg: weightKg,
            reps: reps,
            durationSec: durationSec,
            distanceM: distanceM,
            rpe: nil,
            isCompleted: isCompleted,
            createdAt: 1_000,
            updatedAt: 1_000,
            deletedAt: nil,
            syncStatus: .pending
        )
    }

    private func makeExercise(trackingType: ExerciseTrackingType) -> Exercise {
        Exercise(
            id: "ex-1",
            slug: "test-ex",
            nameZh: "测试动作",
            nameEn: "Test Exercise",
            aliases: [],
            descriptionZh: "测试描述",
            primaryMuscles: [.chest],
            secondaryMuscles: [.triceps],
            equipment: ["Barbell"],
            movementPatterns: ["Push"],
            difficulty: "intermediate",
            trackingType: trackingType,
            met: 5.0,
            isCustom: false,
            createdAt: 1_000,
            updatedAt: 1_000,
            deletedAt: nil,
            syncStatus: .synced
        )
    }

    @Test("Session volume excludes incomplete and warmup sets")
    func testSessionVolumeExcludesIncompleteAndWarmupSets() {
        let sets = [
            makeSet(setType: .warmup, weightKg: 40, reps: 12, isCompleted: true),
            makeSet(setType: .working, weightKg: 80, reps: 8, isCompleted: true),
            makeSet(setType: .drop, weightKg: 60, reps: 10, isCompleted: true),
            makeSet(setType: .working, weightKg: 100, reps: 5, isCompleted: false),
        ]

        let volume = WorkoutMetricsCalculator.sessionVolumeKg(sets: sets)
        #expect(volume == 1240.0)
    }

    @Test("Epley 1RM handles 1 rep, multiple reps, and zero reps")
    func testEpley1RM() {
        #expect(WorkoutMetricsCalculator.estimated1RM(weightKg: 100, reps: 1) == 100.0)
        #expect(abs(WorkoutMetricsCalculator.estimated1RM(weightKg: 100, reps: 10) - 133.3333) < 0.01)
        #expect(WorkoutMetricsCalculator.estimated1RM(weightKg: 100, reps: 0) == 0.0)
        #expect(WorkoutMetricsCalculator.estimated1RM(weightKg: 0, reps: 10) == 0.0)
    }

    @Test("Personal record adapts to all four exercise tracking types")
    func testPersonalRecordByTrackingType() {
        // weightedReps: max Epley 1RM
        let weightedEx = makeExercise(trackingType: .weightedReps)
        let weightedPR = WorkoutMetricsCalculator.personalRecord(
            for: weightedEx,
            completedSets: [
                makeSet(setType: .warmup, weightKg: 150, reps: 5),
                makeSet(weightKg: 100, reps: 5),   // 116.67
                makeSet(weightKg: 95, reps: 10),   // 126.67
            ]
        )
        #expect(weightedPR == .weighted(estimated1RMKg: 95.0 * (1.0 + 10.0 / 30.0), bestWeightKg: 95.0, reps: 10))

        // bodyweightReps: max added weight then max reps (0 kg supported cleanly)
        let bwEx = makeExercise(trackingType: .bodyweightReps)
        let bwPurePR = WorkoutMetricsCalculator.personalRecord(
            for: bwEx,
            completedSets: [
                makeSet(weightKg: 0, reps: 12),
                makeSet(weightKg: nil, reps: 18),
            ]
        )
        #expect(bwPurePR == .bodyweight(addedWeightKg: 0, maxReps: 18))

        let bwWeightedPR = WorkoutMetricsCalculator.personalRecord(
            for: bwEx,
            completedSets: [
                makeSet(weightKg: nil, reps: 20),
                makeSet(weightKg: 15, reps: 8),
                makeSet(weightKg: 15, reps: 10),
            ]
        )
        #expect(bwWeightedPR == .bodyweight(addedWeightKg: 15, maxReps: 10))

        // duration: max durationSec
        let durationEx = makeExercise(trackingType: .duration)
        let durationPR = WorkoutMetricsCalculator.personalRecord(
            for: durationEx,
            completedSets: [
                makeSet(durationSec: 45),
                makeSet(durationSec: 95),
            ]
        )
        #expect(durationPR == .duration(maxSeconds: 95))

        // cardio: max distanceM or durationSec
        let cardioEx = makeExercise(trackingType: .cardio)
        let cardioPR = WorkoutMetricsCalculator.personalRecord(
            for: cardioEx,
            completedSets: [
                makeSet(durationSec: 1200, distanceM: 3000),
                makeSet(durationSec: 1800, distanceM: 5200),
            ]
        )
        #expect(cardioPR == .cardio(maxDistanceM: 5200, maxDurationSeconds: 1800))
    }
}
