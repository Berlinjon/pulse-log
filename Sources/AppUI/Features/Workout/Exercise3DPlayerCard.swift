import SwiftUI
import enum CoreDomain.AppLanguage

#if os(iOS) && canImport(ExercisePlayer)
import UIKit
import ExercisePlayer

/// Minimalist 3D interactive exercise player card for Pulse Log.
/// Supports 360° orbit rotation, pinch zoom, 0.5× slow-motion, male/female switch,
/// correct/incorrect form comparison, and bidirectional single-muscle highlighting in `#FF4D4F`.
public struct Exercise3DPlayerCard: View {
    public let exercise3DId: String
    public let dataFolderURL: URL
    public let exerciseNameZh: String

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("pulselog.preferred3DModelSex") private var preferredSexRaw: String = "male"
    @State private var loadedExercise: Exercise?
    @State private var loadError: String?
    @State private var isSceneReady: Bool = false

    @State private var sex: ExerciseSex = .male
    @State private var hasAppliedPreferredSex: Bool = false
    @State private var isPlaying: Bool = true
    @State private var isSlowMotion: Bool = false
    @State private var selectedMuscleIndex: Int = 0
    @State private var selectedMistake: Exercise.Mistake?
    @State private var showingWrongForm: Bool = true

    public init(exercise3DId: String, dataFolderURL: URL, exerciseNameZh: String) {
        self.exercise3DId = exercise3DId
        self.dataFolderURL = dataFolderURL
        self.exerciseNameZh = exerciseNameZh
    }

    private var library: ExerciseLibrary {
        ExerciseLibrary(folder: dataFolderURL)
    }

    private var playerTheme: ExerciseTheme {
        colorScheme == .dark ? .darkest : .silver
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            if let exercise = loadedExercise {
                stageView(for: exercise)
                muscleChipsBar(for: exercise)
                if !exercise.mistakes.isEmpty {
                    mistakeSection(for: exercise)
                }
            } else if let loadError {
                VStack(spacing: 6) {
                    Image(systemName: "cube.transparent")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(L10n.t("3d.load_failed"))
                        .font(.subheadline.weight(.medium))
                    Text(loadError)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .background(AppTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                ZStack {
                    AppTheme.subtleFill
                    ProgressView(L10n.t("3d.preparing"))
                        .font(.caption)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .pulseCard()
        .onAppear {
            if !hasAppliedPreferredSex {
                hasAppliedPreferredSex = true
                sex = (preferredSexRaw == "female") ? .female : .male
            }
        }
        .task(id: exercise3DId) {
            loadCatalogEntry()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Label(L10n.t("3d.title"), systemImage: "cube.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.coralAccent)

            Spacer()

            Picker(L10n.t("3d.model_sex"), selection: $sex) {
                Text(L10n.t("settings.3d.male")).tag(ExerciseSex.male)
                Text(L10n.t("settings.3d.female")).tag(ExerciseSex.female)
            }
            .pickerStyle(.segmented)
            .frame(width: 92)
            .onChange(of: sex) { _, _ in
                isSceneReady = false
                Haptics.light()
            }
        }
    }

    private func stageView(for exercise: Exercise) -> some View {
        ZStack {
            Pulse3DPlayerRepresentable(
                exercise: exercise,
                sex: sex,
                library: library,
                isPlaying: isPlaying,
                playbackRate: isSlowMotion ? 0.5 : 1.0,
                mistake: selectedMistake,
                showingWrongForm: showingWrongForm,
                selectedMuscleIndex: $selectedMuscleIndex,
                theme: playerTheme,
                accentColor: UIColor(red: 1.0, green: 0.30, blue: 0.31, alpha: 1.0),
                onReady: {
                    withAnimation(.easeOut(duration: 0.2)) {
                        isSceneReady = true
                    }
                },
                onError: { err in
                    loadError = err.localizedDescription
                }
            )

            if !isSceneReady {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    ProgressView(L10n.t("3d.loading"))
                        .font(.caption)
                }
            }

            // Bottom overlay controls
            VStack {
                if let mistake = selectedMistake {
                    HStack {
                        Label(
                            showingWrongForm
                                ? L10n.f("3d.wrong_form_prefix", Exercise3DZhTranslator.mistakeLabel(mistake.label))
                                : L10n.t("3d.correct_form_compare"),
                            systemImage: showingWrongForm ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(showingWrongForm ? AppTheme.coralAccent : AppTheme.nutritionGreen)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        Spacer()
                    }
                    .padding(10)
                }

                Spacer()

                HStack(spacing: 8) {
                    Text(L10n.t("3d.gesture_hint"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())

                    Spacer()

                    Button {
                        isSlowMotion.toggle()
                        Haptics.light()
                    } label: {
                        Text(isSlowMotion ? "0.5×" : "1.0×")
                            .font(.caption.bold().monospacedDigit())
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(isSlowMotion ? AppTheme.coralAccent : Color.primary.opacity(0.08))
                            .foregroundStyle(isSlowMotion ? .white : .primary)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        isPlaying.toggle()
                        Haptics.light()
                    } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.caption.bold())
                            .frame(width: 30, height: 28)
                            .background(.ultraThinMaterial)
                            .foregroundStyle(.primary)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func muscleChipsBar(for exercise: Exercise) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                muscleChip(title: L10n.t("3d.all_muscles"), index: 0)
                ForEach(Array(exercise.muscles.enumerated()), id: \.offset) { offset, muscle in
                    let idx = offset + 1
                    let pct = Int((muscle.share * 100).rounded())
                    muscleChip(
                        title: "\(Exercise3DZhTranslator.muscleName(muscle.name)) \(pct)%",
                        index: idx
                    )
                }
            }
        }
    }

    private func muscleChip(title: String, index: Int) -> some View {
        let isSelected = selectedMuscleIndex == index
        return Button {
            selectedMuscleIndex = (selectedMuscleIndex == index && index != 0) ? 0 : index
            Haptics.light()
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? AppTheme.coralAccent : AppTheme.subtleFill)
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func mistakeSection(for exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("3d.form_check"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedMistake != nil {
                    Picker(L10n.t("3d.form_compare"), selection: $showingWrongForm) {
                        Text(L10n.t("3d.wrong_demo")).tag(true)
                        Text(L10n.t("3d.compare_correct")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 156)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    mistakeChip(title: L10n.t("3d.standard_view"), mistake: nil)
                    ForEach(exercise.mistakes) { m in
                        mistakeChip(title: Exercise3DZhTranslator.mistakeLabel(m.label), mistake: m)
                    }
                }
            }
        }
    }

    private func mistakeChip(title: String, mistake: Exercise.Mistake?) -> some View {
        let isSelected = selectedMistake == mistake
        return Button {
            selectedMistake = mistake
            if mistake != nil {
                showingWrongForm = true
            }
            Haptics.light()
        } label: {
            Text(title)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? AppTheme.coralAccent.opacity(0.16) : AppTheme.subtleFill)
                .foregroundStyle(isSelected ? AppTheme.coralAccent : .primary)
                .overlay(
                    Capsule().stroke(isSelected ? AppTheme.coralAccent : .clear, lineWidth: 1)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func loadCatalogEntry() {
        do {
            let all = try library.exercises()
            if let match = all.first(where: { $0.id == exercise3DId }) {
                loadedExercise = match
                loadError = nil
            } else {
                loadError = L10n.f("3d.not_found_in_catalog", exercise3DId)
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}

// MARK: - UIViewRepresentable Wrapper (adds 0.5x slow-motion + muscle selection sync)

private struct Pulse3DPlayerRepresentable: UIViewRepresentable {
    let exercise: Exercise
    let sex: ExerciseSex
    let library: ExerciseLibrary
    let isPlaying: Bool
    let playbackRate: Double
    let mistake: Exercise.Mistake?
    let showingWrongForm: Bool
    @Binding var selectedMuscleIndex: Int
    let theme: ExerciseTheme
    let accentColor: UIColor
    let onReady: () -> Void
    let onError: (any Error) -> Void

    final class Coordinator: NSObject {
        var loadedKey: String?
        var appliedMuscleIndex: Int = 0
        weak var playerView: ExercisePlayerView?
        private var slowLink: CADisplayLink?
        private var lastTick: CFTimeInterval?
        private var fractionalFrame: Double = 0
        private var targetFPS: Double = 15

        @MainActor
        func syncPlayback(isPlaying: Bool, rate: Double, nativeFPS: Int) {
            guard let playerView else { return }
            if !isPlaying {
                stopSlowClock()
                playerView.playing = false
                return
            }
            if abs(rate - 1.0) < 0.01 {
                stopSlowClock()
                playerView.playing = true
            } else {
                playerView.playing = false
                targetFPS = max(1, Double(nativeFPS) * rate)
                startSlowClock()
            }
        }

        @MainActor
        private func startSlowClock() {
            guard slowLink == nil else { return }
            lastTick = nil
            fractionalFrame = 0
            let link = CADisplayLink(target: self, selector: #selector(handleSlowTick(_:)))
            link.add(to: .main, forMode: .common)
            slowLink = link
        }

        @MainActor
        func stopSlowClock() {
            slowLink?.invalidate()
            slowLink = nil
            lastTick = nil
            fractionalFrame = 0
        }

        @MainActor
        @objc private func handleSlowTick(_ link: CADisplayLink) {
            guard let playerView, playerView.frameCount > 0 else { return }
            let prev = lastTick ?? link.timestamp
            let dt = min(1.0 / 12.0, max(0, link.timestamp - prev))
            lastTick = link.timestamp
            fractionalFrame += dt * targetFPS
            let step = Int(fractionalFrame)
            if step > 0 {
                fractionalFrame -= Double(step)
                playerView.currentFrame = (playerView.currentFrame + step) % playerView.frameCount
            }
        }

        deinit {
            slowLink?.invalidate()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ExercisePlayerView {
        let view = ExercisePlayerView()
        context.coordinator.playerView = view
        view.onReady = { onReady() }
        view.onError = { err in onError(err) }
        view.onMuscle = { idx in
            context.coordinator.appliedMuscleIndex = idx
            DispatchQueue.main.async {
                if selectedMuscleIndex != idx {
                    selectedMuscleIndex = idx
                }
            }
        }
        return view
    }

    func updateUIView(_ view: ExercisePlayerView, context: Context) {
        let coord = context.coordinator
        coord.playerView = view
        view.theme = theme
        view.wrong = showingWrongForm
        view.mistake = mistake

        let key = "\(exercise.id)-\(sex.rawValue)"
        if coord.loadedKey != key {
            coord.loadedKey = key
            coord.appliedMuscleIndex = 0
            view.load(exercise, sex, from: library, accent: accentColor)
        }

        if coord.appliedMuscleIndex != selectedMuscleIndex {
            coord.appliedMuscleIndex = selectedMuscleIndex
            view.select(muscle: selectedMuscleIndex)
        }

        coord.syncPlayback(isPlaying: isPlaying, rate: playbackRate, nativeFPS: exercise.fps)
    }

    static func dismantleUIView(_ uiView: ExercisePlayerView, coordinator: Coordinator) {
        coordinator.stopSlowClock()
        uiView.playing = false
    }
}

// MARK: - Chinese Localization Helpers for 3D Muscle & Mistake Labels

private enum Exercise3DZhTranslator {
    static let muscleMap: [String: String] = [
        "Quads": "股四头肌",
        "Glutes": "臀部",
        "Hamstrings": "腘绳肌",
        "Adductors": "内收肌",
        "Abductors": "外展肌",
        "Calves": "小腿",
        "Lower Back": "下背部",
        "Upper Back": "上背部",
        "Lats": "背阔肌",
        "Traps": "斜方肌",
        "Chest": "胸大肌",
        "Upper Chest": "上胸",
        "Lower Chest": "下胸",
        "Front Delts": "三角肌前束",
        "Side Delts": "三角肌中束",
        "Rear Delts": "三角肌后束",
        "Shoulders": "肩部",
        "Biceps": "肱二头肌",
        "Triceps": "肱三头肌",
        "Forearms": "前臂",
        "Abs": "腹直肌",
        "Obliques": "腹斜肌",
        "Core": "核心",
        "Hip Flexors": "髋屈肌",
    ]

    static let mistakeMap: [String: String] = [
        "Arms do not straighten": "手臂未完全伸直",
        "Arms go too far back": "手臂后伸过度",
        "Arms go too high": "手臂举得过高",
        "Arms go too low": "手臂下放过低",
        "Arms stop short": "手臂行程不足",
        "Arms stop too early": "手臂过早停止",
        "Back knee stays too high": "后膝下沉不足",
        "Back leaves the pad": "背部离开靠垫",
        "Back moves only a little": "背部活动幅度过小",
        "Back rounds": "腰背弓起",
        "Back stays flat": "背部未充分伸展",
        "Bar stops too high": "杠铃下放不够深",
        "Body jerks up": "身体猛拉借力",
        "Body leans away": "身体向一侧倾斜躲避",
        "Body leans forward to help": "身体前倾借力",
        "Body rocks forward": "身体前晃借力",
        "Body swings": "身体摆动借力",
        "Body swings to help": "身体晃动借力",
        "Body tips to one side": "身体侧倾失衡",
        "Chest caves in": "含胸塌背",
        "Chest falls forward": "上身过度前倾",
        "Chest rolls forward": "胸部内扣含胸",
        "Chin is pulled to the chest": "下巴过度内收贴胸",
        "Chin reaches for the bar": "伸脖子凑向单杠",
        "Chin stays below the bar": "下巴未拉过单杠",
        "Elbows bend into a press": "手肘弯曲变成推举",
        "Elbows bend too much": "手肘弯曲过度",
        "Elbows drift forward": "手肘前移代偿",
        "Elbows drop": "手肘下掉",
        "Elbow leaves the side": "手肘离开身体两侧",
        "Elbows flare out": "手肘过度外展",
        "Elbows spread apart": "双肘向外张开",
        "Elbows stop too early": "手肘行程不足",
        "Eyes leave the weight": "视线离开负重",
        "Foot lands too far in front": "落脚位置过于靠前",
        "Going up too far": "上举幅度过高",
        "Hands stop too high": "双手下放不足",
        "Head drops forward": "低头颈部前探",
        "Head is thrown back": "仰头甩颈",
        "Head pushes forward": "头部前伸代偿",
        "Heels come off the floor": "脚跟离地",
        "Heels rise only half of the way": "脚跟提踵幅度不足",
        "Hips are too high": "臀部抬得过高",
        "Hips come off the bench": "臀部离开凳面",
        "Hips drop": "臀部下沉塌腰",
        "Hips lift to help": "抬臀借力",
        "Hips roll back": "臀部后翻借力",
        "Hips roll back with the chest": "髋部随胸部一起后翻",
        "Hips roll open": "骨盆翻转不稳",
        "Hips sag": "塌腰掉臀",
        "Hips sit back to pull": "坐臀后仰借力",
        "Hips start too low": "起始臀位过低",
        "Hips stop too low": "髋部顶起不足",
        "Knees bend too much": "膝盖弯曲过度",
        "Knees cave in": "膝盖内扣",
        "Knees do not straighten": "膝盖未完全伸直",
        "Leaning back at the top": "顶端过度后仰",
        "Leaning back to pull": "后仰借力下拉",
        "Leaning far back": "上身过度后仰",
        "Leaning on the weight": "借重物前倾压身",
        "Leg stops halfway": "腿部行程只做一半",
        "Legs kick to help": "踢腿借力",
        "Legs lift only a little": "抬腿幅度过小",
        "Legs open only halfway": "双腿打开幅度不足",
        "Lower back arches": "下背部过度反弓",
        "Lower back lifts off the floor": "下背部离开地面",
        "Not deep enough": "下放深度不足",
        "Not far enough": "活动幅度不足",
        "Only half of the way": "动作只做半程",
        "Only half of the way down": "下放只到半程",
        "Only the arms move": "只有手臂在动",
        "Pulling on the neck": "双手拉扯颈部",
        "Rushing the reps": "节奏过快失控",
        "Shoulders creep up to the ears": "耸肩代偿",
        "Shoulders rise only a little": "肩部上提幅度不足",
        "Shoulders roll forward": "圆肩前扣",
        "Squat is too shallow": "下蹲深度不足",
        "Squatting instead of hinging": "用深蹲代替髋铰链",
        "Too much up and down": "重心上下起伏过大",
        "Torso tips over the front leg": "躯干过度前倾压前腿",
        "Upper back slouches": "上背佝偻含胸",
        "Weight drifts forward": "负重远离身体前飘",
        "Wrists bend back": "手腕过度后翻",
    ]

    static func muscleName(_ english: String) -> String {
        guard AppLanguage.current == .zhHans else { return english }
        return muscleMap[english] ?? english
    }

    static func mistakeLabel(_ english: String) -> String {
        guard AppLanguage.current == .zhHans else { return english }
        return mistakeMap[english] ?? english
    }
}
#endif
