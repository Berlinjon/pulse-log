import Foundation
import CoreDomain
import AppUI

#if os(iOS) && canImport(WatchConnectivity)
import WatchConnectivity

/// Bridges Pulse Log's local-first SQLite `AppStore` to the paired Apple Watch via `WCSession`.
/// Works on free Personal Team accounts (zero CloudKit/HealthKit entitlements required).
@MainActor
final class PhoneWatchBridge: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchBridge()

    private weak var store: AppStore?
    private var syncTimer: Timer?
    private var lastPushedFingerprint: WatchSnapshot?

    private override init() {
        super.init()
    }

    func attach(store: AppStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState != .activated {
            session.activate()
        }
        pushSnapshot(force: true)

        // Lightweight coalesced observer so any UI or timer update on iPhone mirrors to Watch automatically.
        syncTimer?.invalidate()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushSnapshot(force: false)
            }
        }
    }

    func pushSnapshot(force: Bool = false) {
        guard let store, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let snapshot = buildSnapshot(from: store)
        // Skip duplicate context pushes unless forced or meaningful fields changed.
        if !force, let prev = lastPushedFingerprint {
            let same = prev.todayKcalRemaining == snapshot.todayKcalRemaining
                && prev.todayWaterMl == snapshot.todayWaterMl
                && prev.streakDays == snapshot.streakDays
                && prev.restTimerEndAtMs == snapshot.restTimerEndAtMs
                && prev.activeWorkout == snapshot.activeWorkout
            if same { return }
        }
        lastPushedFingerprint = snapshot

        guard let payload = snapshot.encodedDictionary() else { return }
        try? session.updateApplicationContext(payload)
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    private func buildSnapshot(from store: AppStore) -> WatchSnapshot {
        let nowMs = DateKey.nowUnixMs()
        let endMs = store.restTimerEndDate.map { Int64($0.timeIntervalSince1970 * 1000.0) }

        var workoutSummary: WatchWorkoutSummary?
        if let active = store.activeSession {
            let allSets = store.activeExerciseGroups.flatMap { group in
                group.sets.map { (group.exercise, $0) }
            }
            let completedCount = allSets.filter(\.1.isCompleted).count
            let nextPair = allSets.first(where: { !$0.1.isCompleted })
            let nextLabel: String? = nextPair.map { ex, set in
                Self.formatSetLabel(exercise: ex, set: set)
            }
            workoutSummary = WatchWorkoutSummary(
                sessionTitle: active.title,
                activeExerciseNameZh: nextPair?.0.nameZh ?? store.activeExerciseGroups.last?.exercise.nameZh,
                nextSetId: nextPair?.1.id,
                nextSetLabel: nextLabel,
                completedSetsCount: completedCount,
                totalSetsCount: allSets.count
            )
        }

        return WatchSnapshot(
            updatedAtMs: nowMs,
            todayKcalRemaining: store.todaySummary.remainingKcal,
            todayKcalConsumed: store.todaySummary.totalKcal,
            todayKcalTarget: store.todaySummary.targetKcal,
            todayWaterMl: store.todayWaterMl,
            todayWaterTargetMl: store.userProfile.dailyWaterMlTarget,
            streakDays: store.currentStreakDays,
            restTimerRemainingSec: store.restTimerRemainingSec,
            restTimerEndAtMs: endMs,
            activeWorkout: workoutSummary
        )
    }

    private static func formatSetLabel(exercise: Exercise, set: WorkoutSet) -> String {
        switch exercise.trackingType {
        case .weightedReps:
            let w = set.weightKg.map { String(format: "%g", $0) } ?? "0"
            let r = set.reps ?? 0
            return "第 \(set.setNumber) 组 · \(w) kg × \(r) 次"
        case .bodyweightReps:
            let r = set.reps ?? 0
            if let added = set.weightKg, added > 0 {
                return "第 \(set.setNumber) 组 · +\(String(format: "%g", added)) kg × \(r) 次"
            }
            return "第 \(set.setNumber) 组 · 自重 × \(r) 次"
        case .duration:
            return "第 \(set.setNumber) 组 · \(set.durationSec ?? 0) 秒"
        case .cardio:
            return "第 \(set.setNumber) 组 · \((set.durationSec ?? 0) / 60) 分钟"
        }
    }

    private func handleCommand(_ command: WatchCommand) {
        guard let store else { return }
        switch command {
        case .requestSnapshot:
            break
        case let .addWater(ml):
            try? store.addQuickWater(max(50, min(2000, ml)))
        case .undoLastWater:
            try? store.undoLatestWater()
        case let .completeSet(setId):
            for group in store.activeExerciseGroups {
                if var target = group.sets.first(where: { $0.id == setId }) {
                    target.isCompleted = true
                    try? store.updateActiveSet(target, triggerRestTimerIfCompleted: true)
                    break
                }
            }
        case let .adjustRestTimer(deltaSec):
            store.adjustRestTimer(delta: deltaSec)
        case .skipRestTimer:
            store.skipRestTimer()
        }
        pushSnapshot(force: true)
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        Task { @MainActor in
            self.pushSnapshot(force: true)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let cmd = WatchCommand.decode(from: message) else { return }
        Task { @MainActor in
            self.handleCommand(cmd)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        guard let cmd = WatchCommand.decode(from: message) else {
            replyHandler([:])
            return
        }
        nonisolated(unsafe) let sendReply = replyHandler
        Task { @MainActor in
            self.handleCommand(cmd)
            let data = self.store.flatMap { self.buildSnapshot(from: $0).encodedDictionary() } ?? [:]
            sendReply(data)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let cmd = WatchCommand.decode(from: userInfo) else { return }
        Task { @MainActor in
            self.handleCommand(cmd)
        }
    }
}
#endif
