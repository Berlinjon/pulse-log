import Foundation
import Testing
@testable import CoreDomain

@Suite("WatchSyncModels Tests")
struct WatchSyncModelsTests {

    @Test("WatchSnapshot round-trips cleanly through WCSession dictionary payload")
    func snapshotRoundTrip() throws {
        let workout = WatchWorkoutSummary(
            sessionTitle: "推日训练",
            activeExerciseNameZh: "杠铃卧推",
            nextSetId: "set-2",
            nextSetLabel: "第 2 组 · 60 kg × 8 次",
            completedSetsCount: 1,
            totalSetsCount: 4
        )
        let snapshot = WatchSnapshot(
            updatedAtMs: 1_760_000_000_000,
            todayKcalRemaining: 620,
            todayKcalConsumed: 1380,
            todayKcalTarget: 2000,
            todayWaterMl: 1250,
            todayWaterTargetMl: 2000,
            streakDays: 5,
            restTimerRemainingSec: 75,
            restTimerEndAtMs: 1_760_000_075_000,
            activeWorkout: workout
        )

        let dict = try #require(snapshot.encodedDictionary())
        let decoded = try #require(WatchSnapshot.decode(from: dict))
        #expect(decoded == snapshot)
    }

    @Test("WatchCommand variants round-trip cleanly through WCSession dictionary payload")
    func commandsRoundTrip() throws {
        let commands: [WatchCommand] = [
            .requestSnapshot,
            .addWater(ml: 250),
            .undoLastWater,
            .completeSet(setId: "set-42"),
            .adjustRestTimer(deltaSec: 15),
            .skipRestTimer,
        ]
        for cmd in commands {
            let dict = try #require(cmd.encodedDictionary())
            let decoded = try #require(WatchCommand.decode(from: dict))
            #expect(decoded == cmd)
        }
        #expect(WatchCommand.decode(from: [:]) == nil)
    }

    @Test("WatchSnapshot fingerprint ignores timestamp ticks but detects kcal/water target updates")
    func meaningfulChangesDetection() {
        let base = WatchSnapshot(
            updatedAtMs: 1_760_000_000_000,
            todayKcalRemaining: 620,
            todayKcalConsumed: 1380,
            todayKcalTarget: 2000,
            todayWaterMl: 1250,
            todayWaterTargetMl: 2000,
            streakDays: 5,
            restTimerRemainingSec: 75,
            restTimerEndAtMs: 1_760_000_075_000,
            activeWorkout: nil
        )

        let timestampTickOnly = WatchSnapshot(
            updatedAtMs: 1_760_000_001_500,
            todayKcalRemaining: 620,
            todayKcalConsumed: 1380,
            todayKcalTarget: 2000,
            todayWaterMl: 1250,
            todayWaterTargetMl: 2000,
            streakDays: 5,
            restTimerRemainingSec: 74,
            restTimerEndAtMs: 1_760_000_075_000,
            activeWorkout: nil
        )
        #expect(timestampTickOnly.hasMeaningfulChanges(comparedTo: base) == false)

        let waterTargetUpdated = WatchSnapshot(
            updatedAtMs: 1_760_000_002_000,
            todayKcalRemaining: 620,
            todayKcalConsumed: 1380,
            todayKcalTarget: 2000,
            todayWaterMl: 1250,
            todayWaterTargetMl: 2500,
            streakDays: 5,
            restTimerRemainingSec: 75,
            restTimerEndAtMs: 1_760_000_075_000,
            activeWorkout: nil
        )
        #expect(waterTargetUpdated.hasMeaningfulChanges(comparedTo: base) == true)

        let kcalTargetUpdated = WatchSnapshot(
            updatedAtMs: 1_760_000_003_000,
            todayKcalRemaining: 620,
            todayKcalConsumed: 1380,
            todayKcalTarget: 2200,
            todayWaterMl: 1250,
            todayWaterTargetMl: 2000,
            streakDays: 5,
            restTimerRemainingSec: 75,
            restTimerEndAtMs: 1_760_000_075_000,
            activeWorkout: nil
        )
        #expect(kcalTargetUpdated.hasMeaningfulChanges(comparedTo: base) == true)
    }
}
