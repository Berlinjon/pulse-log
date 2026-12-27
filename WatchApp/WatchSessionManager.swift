import Foundation
import WatchConnectivity
import WatchKit
import Observation
import CoreDomain

/// Watch-side `WCSession` state store with local rest-timer countdown & wrist haptic notification.
@MainActor
@Observable
final class WatchSessionManager: NSObject, WCSessionDelegate {
    private static let cacheKey = "pulselog.watch.snapshot.cache.v1"

    var snapshot: WatchSnapshot?
    var localRestRemainingSec: Int = 0
    var isPhoneReachable: Bool = false
    var statusBanner: String?

    private var timer: Timer?
    private var lastRestEndMs: Int64?
    private var didFireRestHapticForEndMs: Int64?

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(WatchSnapshot.self, from: data) {
            self.snapshot = cached
            self.lastRestEndMs = cached.restTimerEndAtMs
            updateLocalRestRemaining()
        }
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
        startLocalCountdownTick()
    }

    func requestRefresh() {
        send(.requestSnapshot)
    }

    func addWater(_ ml: Int) {
        WKInterfaceDevice.current().play(.click)
        // Optimistic UI feedback until iPhone replies with authoritative SQLite snapshot.
        if let snap = snapshot {
            applySnapshot(WatchSnapshot(
                updatedAtMs: snap.updatedAtMs,
                todayKcalRemaining: snap.todayKcalRemaining,
                todayKcalConsumed: snap.todayKcalConsumed,
                todayKcalTarget: snap.todayKcalTarget,
                todayWaterMl: snap.todayWaterMl + ml,
                todayWaterTargetMl: snap.todayWaterTargetMl,
                streakDays: snap.streakDays,
                restTimerRemainingSec: snap.restTimerRemainingSec,
                restTimerEndAtMs: snap.restTimerEndAtMs,
                activeWorkout: snap.activeWorkout
            ))
        }
        send(.addWater(ml: ml))
        statusBanner = localizedFormat("watch.status.added_water", bundle: .main, ml)
    }

    func undoLastWater() {
        WKInterfaceDevice.current().play(.directionDown)
        send(.undoLastWater)
        statusBanner = localizedString("watch.status.undone", bundle: .main)
    }

    func completeNextSet() {
        guard let setId = snapshot?.activeWorkout?.nextSetId else { return }
        WKInterfaceDevice.current().play(.success)
        send(.completeSet(setId: setId))
        statusBanner = localizedString("watch.status.set_logged", bundle: .main)
    }

    func adjustRestTimer(deltaSec: Int) {
        WKInterfaceDevice.current().play(.click)
        send(.adjustRestTimer(deltaSec: deltaSec))
    }

    func skipRestTimer() {
        WKInterfaceDevice.current().play(.directionDown)
        localRestRemainingSec = 0
        lastRestEndMs = nil
        send(.skipRestTimer)
    }

    private func send(_ command: WatchCommand) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              let payload = command.encodedDictionary() else { return }

        if session.isReachable {
            session.sendMessage(payload, replyHandler: { [weak self] reply in
                if let snap = WatchSnapshot.decode(from: reply) {
                    Task { @MainActor in
                        self?.applySnapshot(snap)
                    }
                }
            }, errorHandler: { [weak self] _ in
                session.transferUserInfo(payload)
                Task { @MainActor in
                    self?.statusBanner = localizedString("watch.status.queued", bundle: .main)
                }
            })
        } else {
            session.transferUserInfo(payload)
        }
    }

    private func applySnapshot(_ snap: WatchSnapshot) {
        self.snapshot = snap
        self.lastRestEndMs = snap.restTimerEndAtMs
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
        updateLocalRestRemaining()
    }

    private func startLocalCountdownTick() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateLocalRestRemaining()
            }
        }
    }

    private func updateLocalRestRemaining() {
        guard let endMs = lastRestEndMs else {
            localRestRemainingSec = 0
            return
        }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let rem = max(0, Int(ceil(Double(endMs - nowMs) / 1000.0)))
        let previous = localRestRemainingSec
        localRestRemainingSec = rem

        if previous > 0 && rem == 0 && didFireRestHapticForEndMs != endMs {
            didFireRestHapticForEndMs = endMs
            WKInterfaceDevice.current().play(.notification)
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        let reachable = session.isReachable
        let initialSnapshot = WatchSnapshot.decode(from: session.receivedApplicationContext)
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if let initialSnapshot {
                self.applySnapshot(initialSnapshot)
            }
            self.requestRefresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if reachable {
                self.requestRefresh()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snap = WatchSnapshot.decode(from: applicationContext) else { return }
        Task { @MainActor in
            self.applySnapshot(snap)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let snap = WatchSnapshot.decode(from: message) else { return }
        Task { @MainActor in
            self.applySnapshot(snap)
        }
    }
}
