import SwiftUI
import Observation
import CoreDomain

public enum SetCountdownCue: Equatable, Sendable {
    case none
    case countdownTick(Int)
    case finished
}

public enum SetCountdownLogic {
    /// Clamped remaining fraction in [0, 1] for the circular logo ring progress.
    public static func remainingFraction(remainingSec: Double, totalSec: Double) -> Double {
        guard totalSec > 0 else { return 0 }
        return min(1.0, max(0.0, remainingSec / totalSec))
    }

    /// Computes whether crossing from `previousWholeSec` to `currentWholeSec` should trigger a cue.
    /// Fires `.countdownTick(3|2|1)` when entering 3, 2, or 1 seconds remaining, and `.finished` at 0.
    public static func cueForTransition(previousWholeSec: Int, currentWholeSec: Int) -> SetCountdownCue {
        guard currentWholeSec < previousWholeSec else { return .none }
        if currentWholeSec == 0 {
            return .finished
        }
        if (1...3).contains(currentWholeSec) {
            return .countdownTick(currentWholeSec)
        }
        return .none
    }

    /// Smart default duration (Option 1A):
    /// 1. User's saved per-exercise override (if they adjusted this exercise previously)
    /// 2. Duration / cardio exercise's own set `durationSec`
    /// 3. Rep-based estimate: `reps * 3.5s` rounded up to 5s increments, clamped to 15...180s
    public static func recommendedDuration(
        for exercise: Exercise,
        set: WorkoutSet,
        savedOverrides: [String: Int]
    ) -> Int {
        if let saved = savedOverrides[exercise.id], saved >= 5 {
            return min(300, max(5, saved))
        }
        switch exercise.trackingType {
        case .duration, .cardio:
            if let sec = set.durationSec, sec > 0 {
                return min(300, max(5, sec))
            }
            return 60
        case .weightedReps, .bodyweightReps:
            let reps = max(1, set.reps ?? 10)
            let raw = Double(reps) * 3.5
            let rounded5 = Int(ceil(raw / 5.0)) * 5
            return min(180, max(15, rounded5))
        }
    }

    public static func formattedTime(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        if mins > 0 {
            return String(format: "%d:%02d", mins, secs)
        }
        return "\(secs)s"
    }
}

public enum SetTimerDurationStore {
    private static let key = "pulselog.setActionTimerByExercise"

    public static func loadAll() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    public static func save(seconds: Int, forExerciseId exerciseId: String) {
        var map = loadAll()
        map[exerciseId] = min(300, max(5, seconds))
        UserDefaults.standard.set(map, forKey: key)
    }
}

@MainActor
@Observable
public final class SetActionTimerController {
    public enum Phase: Equatable {
        case idle
        case running
        case paused
        case finished
    }

    public private(set) var phase: Phase = .idle
    public private(set) var activeSetId: String?
    public private(set) var activeExerciseId: String?
    public private(set) var activeExerciseName: String?
    public private(set) var activeSetNumber: Int?
    public private(set) var remainingSec: Double = 45
    public private(set) var totalSec: Double = 45
    public private(set) var pulseBeatToken: Int = 0
    public private(set) var finishAnimationToken: Int = 0
    public var soundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(soundEnabled, forKey: Self.soundKey)
        }
    }

    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var lastAnnouncedWholeSec: Int = 45
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored public var onAutoCompleteSet: ((String) -> Void)?

    private static let soundKey = "pulselog.setActionTimerSoundEnabled"

    public init() {
        if UserDefaults.standard.object(forKey: Self.soundKey) == nil {
            self.soundEnabled = true
        } else {
            self.soundEnabled = UserDefaults.standard.bool(forKey: Self.soundKey)
        }
    }

    public var displayedWholeSec: Int {
        switch phase {
        case .idle:
            return Int(totalSec.rounded())
        case .finished:
            return 0
        case .running, .paused:
            return max(0, Int(ceil(remainingSec)))
        }
    }

    public var progressFraction: Double {
        switch phase {
        case .idle:
            return 1.0
        case .finished:
            return 0.0
        case .running, .paused:
            return SetCountdownLogic.remainingFraction(remainingSec: remainingSec, totalSec: totalSec)
        }
    }

    public var isWarningCountdown: Bool {
        phase == .running && (1...3).contains(displayedWholeSec)
    }

    public func isCountingSet(_ setId: String) -> Bool {
        (phase == .running || phase == .paused) && activeSetId == setId
    }

    public func start(exercise: Exercise, set: WorkoutSet) {
        let overrides = SetTimerDurationStore.loadAll()
        let seconds = SetCountdownLogic.recommendedDuration(for: exercise, set: set, savedOverrides: overrides)
        activeSetId = set.id
        activeExerciseId = exercise.id
        activeExerciseName = exercise.localizedName()
        activeSetNumber = set.setNumber
        totalSec = Double(seconds)
        remainingSec = Double(seconds)
        lastAnnouncedWholeSec = seconds

        if soundEnabled {
            WorkoutCountdownSoundPlayer.shared.prepare()
        }
        Haptics.light()
        runCountdown(forSeconds: Double(seconds))
    }

    public func pause() {
        guard phase == .running else { return }
        tickTask?.cancel()
        tickTask = nil
        if let endDate {
            remainingSec = max(0, endDate.timeIntervalSinceNow)
        }
        endDate = nil
        phase = .paused
        Haptics.light()
    }

    public func resume() {
        guard phase == .paused, remainingSec > 0 else { return }
        if soundEnabled {
            WorkoutCountdownSoundPlayer.shared.prepare()
        }
        Haptics.light()
        runCountdown(forSeconds: remainingSec)
    }

    public func stopAndReset() {
        tickTask?.cancel()
        tickTask = nil
        endDate = nil
        activeSetId = nil
        activeExerciseId = nil
        activeExerciseName = nil
        activeSetNumber = nil
        phase = .idle
        remainingSec = totalSec
    }

    public func adjustDuration(deltaSec: Int) {
        let newTotal = Double(min(300, max(5, Int(totalSec.rounded()) + deltaSec)))
        totalSec = newTotal
        if let exId = activeExerciseId {
            SetTimerDurationStore.save(seconds: Int(newTotal.rounded()), forExerciseId: exId)
        }

        switch phase {
        case .running:
            let currentLeft = endDate.map { max(0, $0.timeIntervalSinceNow) } ?? remainingSec
            let nextLeft = max(1, min(newTotal, currentLeft + Double(deltaSec)))
            remainingSec = nextLeft
            runCountdown(forSeconds: nextLeft)
        case .paused:
            remainingSec = max(1, min(newTotal, remainingSec + Double(deltaSec)))
        case .idle, .finished:
            remainingSec = newTotal
        }
        Haptics.light()
    }

    private func runCountdown(forSeconds duration: Double) {
        tickTask?.cancel()
        let targetEnd = Date().addingTimeInterval(duration)
        endDate = targetEnd
        phase = .running

        let startWhole = Int(ceil(duration))
        lastAnnouncedWholeSec = startWhole
        if (1...3).contains(startWhole) {
            if soundEnabled {
                WorkoutCountdownSoundPlayer.shared.playCountdownTick()
            }
            pulseBeatToken &+= 1
        }

        let targetSetId = activeSetId
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self else { break }
                let left = max(0, targetEnd.timeIntervalSinceNow)
                let whole = left <= 0 ? 0 : Int(ceil(left))
                let cue = SetCountdownLogic.cueForTransition(
                    previousWholeSec: self.lastAnnouncedWholeSec,
                    currentWholeSec: whole
                )
                self.lastAnnouncedWholeSec = whole
                self.remainingSec = left

                switch cue {
                case .countdownTick:
                    if self.soundEnabled {
                        WorkoutCountdownSoundPlayer.shared.playCountdownTick()
                    }
                    self.pulseBeatToken &+= 1
                    Haptics.light()
                case .finished:
                    if self.soundEnabled {
                        WorkoutCountdownSoundPlayer.shared.playFinishedCue()
                    }
                    self.finishAnimationToken &+= 1
                    Haptics.success()
                case .none:
                    break
                }

                if left <= 0 {
                    self.endDate = nil
                    self.phase = .finished
                    if let targetSetId {
                        self.onAutoCompleteSet?(targetSetId)
                    }
                    break
                }
            }
        }
    }
}

/// Custom ECG waveform matching the Pulse Log app logo silhouette.
private struct PulseECGShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let midY = h * 0.52

        var p = Path()
        p.move(to: CGPoint(x: w * 0.08, y: midY))
        p.addLine(to: CGPoint(x: w * 0.28, y: midY))
        p.addLine(to: CGPoint(x: w * 0.36, y: h * 0.64))
        p.addLine(to: CGPoint(x: w * 0.47, y: h * 0.16))
        p.addLine(to: CGPoint(x: w * 0.59, y: h * 0.84))
        p.addLine(to: CGPoint(x: w * 0.69, y: h * 0.42))
        p.addLine(to: CGPoint(x: w * 0.76, y: midY))
        p.addLine(to: CGPoint(x: w * 0.92, y: midY))
        return p
    }
}

/// Project-logo-styled circular progress ring with animated ECG heartbeat and completion celebration.
private struct PulseLogoRingProgressView: View {
    let progress: Double
    let isRunning: Bool
    let isWarning: Bool
    let isFinished: Bool
    let pulseBeatToken: Int
    let finishAnimationToken: Int

    @State private var ecgScale: CGFloat = 1.0
    @State private var ecgGlowOpacity: Double = 0.25
    @State private var rippleScale: CGFloat = 0.72
    @State private var rippleOpacity: Double = 0.0
    @State private var finishSweep: CGFloat = 1.0
    @State private var finishBurstScale: CGFloat = 0.85
    @State private var finishBurstOpacity: Double = 0.0

    private let darkDisc = Color(red: 0.10, green: 0.11, blue: 0.14)

    private var ringGradient: AngularGradient {
        if isFinished {
            return AngularGradient(
                colors: [AppTheme.nutritionGreen, Color(red: 0.32, green: 0.90, blue: 0.58), AppTheme.nutritionGreen],
                center: .center
            )
        }
        if isWarning {
            return AngularGradient(
                colors: [AppTheme.nutritionAmber, AppTheme.coralAccent, AppTheme.nutritionAmber],
                center: .center
            )
        }
        return AngularGradient(
            colors: [AppTheme.coralAccent, AppTheme.coralSoft, AppTheme.coralAccent],
            center: .center
        )
    }

    private var ecgStrokeColor: Color {
        if isFinished { return AppTheme.nutritionGreen }
        if isWarning { return AppTheme.nutritionAmber }
        return .white
    }

    var body: some View {
        ZStack {
            // Subtle dark emblem disc matching the Pulse Log icon background
            Circle()
                .fill(darkDisc)

            // Expanding pulse ripple on 3-2-1 beats
            Circle()
                .stroke(AppTheme.nutritionAmber.opacity(rippleOpacity), lineWidth: 2.5)
                .scaleEffect(rippleScale)

            // Celebratory green shockwave on completion
            Circle()
                .stroke(AppTheme.nutritionGreen.opacity(finishBurstOpacity), lineWidth: 3)
                .scaleEffect(finishBurstScale)

            // Background ring track
            Circle()
                .stroke(.white.opacity(0.14), lineWidth: 6.5)
                .padding(5)

            // Progress ring arc (drains smoothly as countdown approaches 0; lights up full green on finish)
            Circle()
                .trim(from: 0, to: isFinished ? 1.0 : max(0.0, min(1.0, progress)))
                .stroke(
                    ringGradient,
                    style: StrokeStyle(lineWidth: 6.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .padding(5)
                .shadow(
                    color: (isFinished ? AppTheme.nutritionGreen : AppTheme.coralAccent).opacity(0.45),
                    radius: isWarning || isFinished ? 6 : 3
                )
                .animation(.linear(duration: 0.05), value: progress)

            // Center ECG waveform (logo centerpiece)
            ZStack {
                // Base faint trace during completion sweep
                if isFinished {
                    PulseECGShape()
                        .stroke(
                            AppTheme.nutritionGreen.opacity(0.25),
                            style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                        )
                }

                // Active glowing ECG waveform
                PulseECGShape()
                    .trim(from: 0, to: isFinished ? finishSweep : 1.0)
                    .stroke(
                        ecgStrokeColor,
                        style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(
                        color: (isFinished ? AppTheme.nutritionGreen : (isWarning ? AppTheme.nutritionAmber : AppTheme.coralAccent))
                            .opacity(ecgGlowOpacity),
                        radius: isWarning || isFinished ? 7 : 3
                    )
            }
            .padding(16)
            .scaleEffect(ecgScale)
        }
        .frame(width: 62, height: 62)
        .onChange(of: pulseBeatToken) { _, _ in
            triggerCountdownHeartbeat()
        }
        .onChange(of: finishAnimationToken) { _, _ in
            triggerFinishCelebration()
        }
    }

    private func triggerCountdownHeartbeat() {
        // Sharp systolic pulse + expanding ring ripple synced to each 3-2-1 beep
        withAnimation(.spring(response: 0.14, dampingFraction: 0.45)) {
            ecgScale = 1.28
            ecgGlowOpacity = 0.95
        }
        rippleScale = 0.72
        rippleOpacity = 0.85
        withAnimation(.easeOut(duration: 0.55)) {
            rippleScale = 1.24
            rippleOpacity = 0.0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.easeOut(duration: 0.25)) {
                ecgScale = 1.0
                ecgGlowOpacity = 0.45
            }
        }
    }

    private func triggerFinishCelebration() {
        // Special ECG sweep + double-pulse burst + green shockwave on completion
        finishSweep = 0.0
        finishBurstScale = 0.82
        finishBurstOpacity = 0.95
        ecgScale = 1.0
        ecgGlowOpacity = 1.0

        withAnimation(.easeInOut(duration: 0.42)) {
            finishSweep = 1.0
        }
        withAnimation(.easeOut(duration: 0.70)) {
            finishBurstScale = 1.32
            finishBurstOpacity = 0.0
        }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.spring(response: 0.18, dampingFraction: 0.42)) {
                ecgScale = 1.26
            }
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
                ecgScale = 1.0
                ecgGlowOpacity = 0.65
            }
        }
    }
}

public struct SetActionCountdownBar: View {
    @Bindable public var controller: SetActionTimerController
    public let stopOnDisappear: Bool

    public init(controller: SetActionTimerController, stopOnDisappear: Bool = true) {
        self.controller = controller
        self.stopOnDisappear = stopOnDisappear
    }

    private var statusTitle: String {
        if let name = controller.activeExerciseName, let setNum = controller.activeSetNumber {
            if controller.phase == .finished {
                return L10n.f("countdown.set_finished_title", name, setNum)
            }
            return L10n.f("countdown.set_active_title", name, setNum)
        }
        return L10n.t("countdown.idle_title")
    }

    private var subtitleText: String {
        switch controller.phase {
        case .idle:
            return L10n.t("countdown.subtitle.idle")
        case .running:
            return L10n.t("countdown.subtitle.running")
        case .paused:
            return L10n.t("countdown.subtitle.paused")
        case .finished:
            return L10n.t("countdown.subtitle.finished")
        }
    }

    public var body: some View {
        HStack(spacing: 12) {
            PulseLogoRingProgressView(
                progress: controller.progressFraction,
                isRunning: controller.phase == .running,
                isWarning: controller.isWarningCountdown,
                isFinished: controller.phase == .finished,
                pulseBeatToken: controller.pulseBeatToken,
                finishAnimationToken: controller.finishAnimationToken
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(
                        controller.phase == .finished
                            ? L10n.t("common.done")
                            : SetCountdownLogic.formattedTime(seconds: controller.displayedWholeSec)
                    )
                    .font(.title2.bold().monospacedDigit())
                    .foregroundStyle(
                        controller.phase == .finished
                            ? AppTheme.nutritionGreen
                            : (controller.isWarningCountdown ? AppTheme.nutritionAmber : AppTheme.coralAccent)
                    )
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.15), value: controller.displayedWholeSec)

                    Text(subtitleText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // Compact per-exercise duration fine-tuning (-5s / +5s) when an exercise is active
                if controller.activeExerciseId != nil && controller.phase != .finished {
                    HStack(spacing: 6) {
                        Button {
                            controller.adjustDuration(deltaSec: -5)
                        } label: {
                            Text("-5s")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.subtleFill)
                                .foregroundStyle(.secondary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            controller.adjustDuration(deltaSec: 5)
                        } label: {
                            Text("+5s")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.subtleFill)
                                .foregroundStyle(.secondary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Text(L10n.t("countdown.auto_remember"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 4)

            // Right compact icon controls
            HStack(spacing: 6) {
                if controller.phase == .running {
                    Button {
                        controller.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                            .font(.caption.bold())
                            .frame(width: 30, height: 30)
                            .background(AppTheme.nutritionAmber.opacity(0.18))
                            .foregroundStyle(AppTheme.nutritionAmber)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("countdown.a11y.pause"))
                } else if controller.phase == .paused {
                    Button {
                        controller.resume()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.caption.bold())
                            .frame(width: 30, height: 30)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("countdown.a11y.resume"))
                }

                if controller.phase == .running || controller.phase == .paused {
                    Button {
                        controller.stopAndReset()
                        Haptics.light()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .frame(width: 30, height: 30)
                            .background(AppTheme.subtleFill)
                            .foregroundStyle(.secondary)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("countdown.a11y.stop"))
                }

                Button {
                    controller.soundEnabled.toggle()
                    Haptics.light()
                } label: {
                    Image(systemName: controller.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(controller.soundEnabled ? .secondary : .tertiary)
                        .frame(width: 30, height: 30)
                        .background(AppTheme.subtleFill)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(controller.soundEnabled ? L10n.t("countdown.a11y.mute") : L10n.t("countdown.a11y.unmute"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
        .onDisappear {
            if stopOnDisappear {
                controller.stopAndReset()
            }
        }
    }
}
