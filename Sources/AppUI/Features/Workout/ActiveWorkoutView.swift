import SwiftUI
import CoreDomain

public struct WorkoutColumnSpec: Equatable, Sendable {
    public let primaryLabel: String
    public let secondaryLabel: String?
}

public enum WorkoutTrackingColumns {
    public static func spec(for trackingType: ExerciseTrackingType, language: AppLanguage = .current) -> WorkoutColumnSpec {
        switch trackingType {
        case .weightedReps:
            return WorkoutColumnSpec(primaryLabel: "kg", secondaryLabel: L10n.t("workout.col.reps", language: language))
        case .bodyweightReps:
            return WorkoutColumnSpec(primaryLabel: "+kg", secondaryLabel: L10n.t("workout.col.reps", language: language))
        case .duration:
            return WorkoutColumnSpec(primaryLabel: L10n.t("workout.col.sec", language: language), secondaryLabel: nil)
        case .cardio:
            return WorkoutColumnSpec(primaryLabel: L10n.t("workout.col.sec", language: language), secondaryLabel: L10n.t("workout.col.meters", language: language))
        }
    }
}

public struct ActiveWorkoutView: View {
    @Bindable public var store: AppStore
    @AppStorage("pulselog.autoShow3DOnSetStart") private var autoShow3DOnSetStart: Bool = true
    @State private var showAddExerciseSheet = false
    @State private var detailExercise: Exercise?
    @State private var notes: String = ""
    @State private var showIncompleteFinishDialog = false
    @State private var showEmptyFinishAlert = false
    @State private var showDiscardAlert = false
    @State private var setTimer = SetActionTimerController()
    @State private var autoHideTimerTask: Task<Void, Never>?
    #if os(iOS) && canImport(ExercisePlayer)
    @State private var active3DFollowContext: Active3DFollowContext?
    #endif

    public init(store: AppStore) {
        self.store = store
    }

    private var completedSetCount: Int {
        store.activeExerciseGroups.reduce(0) { acc, group in
            acc + group.sets.filter(\.isCompleted).count
        }
    }

    private var incompleteSetCount: Int {
        store.activeExerciseGroups.reduce(0) { acc, group in
            acc + group.sets.filter { !$0.isCompleted }.count
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if setTimer.phase != .idle {
                    SetActionCountdownBar(controller: setTimer, stopOnDisappear: false)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                ScrollView {
                    VStack(spacing: 14) {
                        ForEach(store.activeExerciseGroups) { group in
                            exerciseCard(group)
                        }

                        Button {
                            showAddExerciseSheet = true
                        } label: {
                            Label(L10n.t("active_workout.add_exercise"), systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppTheme.cardBackground)
                                .foregroundStyle(AppTheme.coralAccent)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        TextField(L10n.t("active_workout.notes_placeholder"), text: $notes)
                            .textFieldStyle(.roundedBorder)

                        Button(role: .destructive) {
                            showDiscardAlert = true
                        } label: {
                            Label(L10n.t("active_workout.discard_button"), systemImage: "trash")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppTheme.cardBackground)
                                .foregroundStyle(.red)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .padding(16)
                }
            }
            .background(AppTheme.pageBackground)
            .animation(.easeInOut(duration: 0.24), value: setTimer.phase == .idle)
            .navigationTitle(store.activeSession?.title ?? L10n.t("active_workout.default_title"))
            .onAppear {
                if notes.isEmpty, let existingNotes = store.activeSession?.notes {
                    notes = existingNotes
                }
                setTimer.onAutoCompleteSet = { completedSetId in
                    completeSetById(completedSetId)
                }
            }
            .onDisappear {
                autoHideTimerTask?.cancel()
                autoHideTimerTask = nil
                setTimer.stopAndReset()
            }
            .onChange(of: setTimer.phase) { _, newPhase in
                autoHideTimerTask?.cancel()
                autoHideTimerTask = nil
                if newPhase == .finished {
                    autoHideTimerTask = Task {
                        try? await Task.sleep(for: .milliseconds(1600))
                        guard !Task.isCancelled else { return }
                        if setTimer.phase == .finished {
                            setTimer.stopAndReset()
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("active_workout.collapse")) {
                        store.isShowingActiveWorkout = false
                    }
                }
                #if os(iOS) && canImport(ExercisePlayer)
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        autoShow3DOnSetStart.toggle()
                        Haptics.light()
                    } label: {
                        Image(systemName: autoShow3DOnSetStart ? "cube.fill" : "cube")
                            .font(.subheadline)
                            .foregroundStyle(autoShow3DOnSetStart ? AppTheme.coralAccent : .secondary)
                    }
                    .accessibilityLabel(
                        autoShow3DOnSetStart
                            ? L10n.t("active_workout.3d_follow.a11y_on")
                            : L10n.t("active_workout.3d_follow.a11y_off")
                    )
                }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("active_workout.finish")) {
                        if completedSetCount == 0 {
                            showEmptyFinishAlert = true
                        } else if incompleteSetCount > 0 {
                            showIncompleteFinishDialog = true
                        } else {
                            try? store.finishActiveWorkout(notes: notes.isEmpty ? nil : notes)
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.coralAccent)
                }
            }
            .confirmationDialog(
                L10n.f("active_workout.incomplete.title", incompleteSetCount),
                isPresented: $showIncompleteFinishDialog,
                titleVisibility: .visible
            ) {
                Button(L10n.f("active_workout.incomplete.save_completed", completedSetCount)) {
                    try? store.finishActiveWorkout(notes: notes.isEmpty ? nil : notes)
                }
                Button(L10n.t("active_workout.discard_button"), role: .destructive) {
                    try? store.discardActiveWorkout()
                }
                Button(L10n.t("active_workout.keep_training"), role: .cancel) {}
            } message: {
                Text(L10n.t("active_workout.incomplete.message"))
            }
            .alert(L10n.t("active_workout.empty.title"), isPresented: $showEmptyFinishAlert) {
                Button(L10n.t("active_workout.discard_button"), role: .destructive) {
                    try? store.discardActiveWorkout()
                }
                Button(L10n.t("active_workout.keep_training"), role: .cancel) {}
            } message: {
                Text(L10n.t("active_workout.empty.message"))
            }
            .alert(L10n.t("active_workout.discard_confirm.title"), isPresented: $showDiscardAlert) {
                Button(L10n.t("active_workout.discard_confirm.action"), role: .destructive) {
                    try? store.discardActiveWorkout()
                }
                Button(L10n.t("common.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.t("active_workout.discard_confirm.message"))
            }
            .sheet(isPresented: $showAddExerciseSheet) {
                NavigationStack {
                    ExerciseLibraryView(store: store) { selected in
                        try? store.appendExerciseToActiveWorkout(selected)
                        showAddExerciseSheet = false
                    }
                    .navigationTitle(L10n.t("active_workout.pick_exercise_title"))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.t("common.close")) { showAddExerciseSheet = false }
                        }
                    }
                }
            }
            .sheet(item: $detailExercise) { ex in
                ExerciseDetailView(store: store, exercise: ex)
            }
            #if os(iOS) && canImport(ExercisePlayer)
            .sheet(item: $active3DFollowContext) { context in
                Workout3DFollowSheet(
                    context: context,
                    setTimer: setTimer,
                    onFinishEarly: {
                        finishCountingSetEarly(setId: context.setId)
                        active3DFollowContext = nil
                    },
                    onDismissToList: {
                        active3DFollowContext = nil
                    }
                )
                .presentationDragIndicator(.visible)
            }
            #endif
        }
    }

    private func exerciseCard(_ group: ActiveWorkoutExerciseGroup) -> some View {
        let cols = WorkoutTrackingColumns.spec(for: group.exercise.trackingType)
        let hasPreviousReference = !group.previousReferenceSets.isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                detailExercise = group.exercise
                Haptics.light()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(group.exercise.localizedName())
                                .font(.headline)
                                .foregroundStyle(.primary)
                            if case .local3DModel = store.mediaProvider.media(for: group.exercise) {
                                Text("3D")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(AppTheme.coralAccent.opacity(0.14))
                                    .foregroundStyle(AppTheme.coralAccent)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(group.exercise.primaryMuscles.map { $0.localizedName() }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text(group.exercise.trackingType.localizedLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if group.exercise.trackingType == .weightedReps || group.exercise.trackingType == .bodyweightReps {
                ExerciseWeightBar(
                    label: group.exercise.trackingType == .bodyweightReps ? L10n.t("active_workout.added_weight") : L10n.t("active_workout.weight"),
                    initialWeightKg: group.sets.compactMap(\.weightKg).first,
                    onCommit: { newWeight in
                        try? store.updateExerciseWeight(exerciseId: group.exercise.id, weightKg: newWeight)
                    }
                )
            }

            HStack {
                Text(L10n.t("workout.col.set")).frame(width: 34, alignment: .leading)
                if hasPreviousReference {
                    Text(L10n.t("workout.col.prev")).frame(width: 68, alignment: .leading)
                }
                if group.exercise.trackingType == .weightedReps || group.exercise.trackingType == .bodyweightReps {
                    Text(L10n.t("workout.col.reps")).frame(maxWidth: .infinity)
                } else {
                    Text(cols.primaryLabel).frame(maxWidth: .infinity)
                    if let sec = cols.secondaryLabel {
                        Text(sec).frame(maxWidth: .infinity)
                    }
                }
                Text(L10n.t("workout.col.done")).frame(width: 40)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)

            ForEach(Array(group.sets.enumerated()), id: \.element.id) { idx, set in
                let prev = idx < group.previousReferenceSets.count ? group.previousReferenceSets[idx] : nil
                let isCounting = setTimer.isCountingSet(set.id)
                InlineSetRow(
                    set: set,
                    trackingType: group.exercise.trackingType,
                    previousRef: prev,
                    showPreviousColumn: hasPreviousReference,
                    isCounting: isCounting,
                    isPaused: isCounting && setTimer.phase == .paused,
                    isWarning: isCounting && setTimer.isWarningCountdown,
                    onUpdate: { updated in
                        try? store.updateActiveSet(updated, triggerRestTimerIfCompleted: false)
                    },
                    onCircleTap: { currentSet in
                        handleSetCircleTap(exercise: group.exercise, set: currentSet)
                    }
                )
            }

            Button {
                try? store.addSetToActiveExercise(exerciseId: group.exercise.id)
            } label: {
                Text(L10n.t("active_workout.add_set"))
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(AppTheme.subtleFill)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .pulseCard()
    }
    private func handleSetCircleTap(exercise: Exercise, set: WorkoutSet) {
        if set.isCompleted {
            var updated = set
            updated.isCompleted = false
            try? store.updateActiveSet(updated, triggerRestTimerIfCompleted: false)
            Haptics.light()
            return
        }

        if setTimer.isCountingSet(set.id) {
            // Finished early: immediately mark completed and stop countdown
            setTimer.stopAndReset()
            var updated = set
            updated.isCompleted = true
            try? store.updateActiveSet(updated, triggerRestTimerIfCompleted: false)
            Haptics.success()
            return
        }

        // Start countdown for this set
        setTimer.start(exercise: exercise, set: set)

        #if os(iOS) && canImport(ExercisePlayer)
        if autoShow3DOnSetStart,
           case let .local3DModel(exercise3DId, dataFolderURL) = store.mediaProvider.media(for: exercise) {
            active3DFollowContext = Active3DFollowContext(
                setId: set.id,
                exerciseName: exercise.localizedName(),
                exercise3DId: exercise3DId,
                dataFolderURL: dataFolderURL
            )
        }
        #endif
    }

    private func finishCountingSetEarly(setId: String) {
        setTimer.stopAndReset()
        completeSetById(setId)
        Haptics.success()
    }

    private func completeSetById(_ setId: String) {
        for group in store.activeExerciseGroups {
            if var target = group.sets.first(where: { $0.id == setId }) {
                if !target.isCompleted {
                    target.isCompleted = true
                    try? store.updateActiveSet(target, triggerRestTimerIfCompleted: false)
                }
                return
            }
        }
    }
}

private struct ExerciseWeightBar: View {
    let label: String
    let initialWeightKg: Double?
    let onCommit: (Double?) -> Void

    @State private var weightText: String

    init(label: String, initialWeightKg: Double?, onCommit: @escaping (Double?) -> Void) {
        self.label = label
        self.initialWeightKg = initialWeightKg
        self.onCommit = onCommit
        _weightText = State(initialValue: initialWeightKg.map { String(format: "%g", $0) } ?? "")
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "scalemass")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(L10n.t("active_workout.weight_placeholder"), text: $weightText)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 112)
                .padding(.vertical, 5)
                .padding(.horizontal, 8)
                .background(AppTheme.subtleFill)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onChange(of: weightText) { _, newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    onCommit(trimmed.isEmpty ? nil : Double(trimmed))
                }
            Text("kg")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}

private struct SetCirclePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

private struct InlineSetRow: View {
    private enum Field: Hashable {
        case primary
        case secondary
    }

    let set: WorkoutSet
    let trackingType: ExerciseTrackingType
    let previousRef: WorkoutSet?
    let showPreviousColumn: Bool
    let isCounting: Bool
    let isPaused: Bool
    let isWarning: Bool
    let onUpdate: (WorkoutSet) -> Void
    let onCircleTap: (WorkoutSet) -> Void

    @State private var primaryText: String
    @State private var secondaryText: String
    @State private var isPulsing: Bool = false
    @FocusState private var focusedField: Field?

    init(
        set: WorkoutSet,
        trackingType: ExerciseTrackingType,
        previousRef: WorkoutSet?,
        showPreviousColumn: Bool,
        isCounting: Bool,
        isPaused: Bool,
        isWarning: Bool,
        onUpdate: @escaping (WorkoutSet) -> Void,
        onCircleTap: @escaping (WorkoutSet) -> Void
    ) {
        self.set = set
        self.trackingType = trackingType
        self.previousRef = previousRef
        self.showPreviousColumn = showPreviousColumn
        self.isCounting = isCounting
        self.isPaused = isPaused
        self.isWarning = isWarning
        self.onUpdate = onUpdate
        self.onCircleTap = onCircleTap

        switch trackingType {
        case .weightedReps, .bodyweightReps:
            _primaryText = State(initialValue: set.reps.map(String.init) ?? "")
            _secondaryText = State(initialValue: "")
        case .duration:
            _primaryText = State(initialValue: set.durationSec.map(String.init) ?? "")
            _secondaryText = State(initialValue: "")
        case .cardio:
            _primaryText = State(initialValue: set.durationSec.map(String.init) ?? "")
            _secondaryText = State(initialValue: set.distanceM.map { String(format: "%g", $0) } ?? "")
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                var next = set
                next.setType = nextSetType(set.setType)
                onUpdate(next)
            } label: {
                Text(setTypeBadge(set.setType, number: set.setNumber))
                    .font(.caption.bold().monospacedDigit())
                    .frame(width: 32, height: 28)
                    .background(set.setType == .warmup ? AppTheme.nutritionAmber.opacity(0.2) : AppTheme.subtleFill)
                    .foregroundStyle(set.setType == .warmup ? AppTheme.nutritionAmber : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            if showPreviousColumn {
                Text(previousText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .frame(width: 68, alignment: .leading)
            }

            TextField("—", text: $primaryText)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($focusedField, equals: .primary)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(focusedField == .primary ? AppTheme.coralAccent.opacity(0.10) : .clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(focusedField == .primary ? AppTheme.coralAccent.opacity(0.45) : .clear, lineWidth: 1)
                )
                .onChange(of: primaryText) { _, newValue in
                    commitValues(primary: newValue, secondary: secondaryText, completed: set.isCompleted)
                }

            if trackingType == .cardio {
                TextField("—", text: $secondaryText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .focused($focusedField, equals: .secondary)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(focusedField == .secondary ? AppTheme.coralAccent.opacity(0.10) : .clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(focusedField == .secondary ? AppTheme.coralAccent.opacity(0.45) : .clear, lineWidth: 1)
                    )
                    .onChange(of: secondaryText) { _, newValue in
                        commitValues(primary: primaryText, secondary: newValue, completed: set.isCompleted)
                    }
            }

            Button {
                onCircleTap(builtSet(primary: primaryText, secondary: secondaryText, completed: set.isCompleted))
            } label: {
                setActionCircle
                    .frame(width: 40, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(SetCirclePressStyle())
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCounting ? activeRingColor.opacity(0.08) : .clear)
                .padding(.horizontal, -6)
                .padding(.vertical, -3)
        )
        .animation(.easeOut(duration: 0.2), value: isCounting)
        .animation(.spring(response: 0.28, dampingFraction: 0.65), value: set.isCompleted)
        .onChange(of: isCounting) { _, counting in
            updatePulseAnimation(active: counting && !isPaused)
        }
        .onChange(of: isPaused) { _, paused in
            updatePulseAnimation(active: isCounting && !paused)
        }
        .onAppear {
            updatePulseAnimation(active: isCounting && !isPaused)
        }
    }

    private var activeRingColor: Color {
        (isPaused || isWarning) ? AppTheme.nutritionAmber : AppTheme.coralAccent
    }

    @ViewBuilder
    private var setActionCircle: some View {
        if set.isCompleted {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.nutritionGreen)
                .transition(.scale(scale: 0.75).combined(with: .opacity))
        } else if isCounting {
            ZStack {
                Circle()
                    .fill(activeRingColor.opacity(isPulsing ? 0.24 : 0.13))
                    .frame(width: 28, height: 28)

                Circle()
                    .stroke(activeRingColor.opacity(0.50), lineWidth: 1.5)
                    .frame(width: 26, height: 26)

                Image(systemName: isPaused ? "pause.fill" : "checkmark")
                    .font(.system(size: isPaused ? 9 : 11, weight: .bold))
                    .foregroundStyle(activeRingColor)
                    .scaleEffect(isPulsing ? 1.12 : 0.96)
            }
            .transition(.scale(scale: 0.85).combined(with: .opacity))
        } else {
            Image(systemName: "circle")
                .font(.title3)
                .foregroundStyle(.secondary)
                .transition(.opacity)
        }
    }

    private func updatePulseAnimation(active: Bool) {
        if active {
            withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        } else {
            withAnimation(.easeOut(duration: 0.15)) {
                isPulsing = false
            }
        }
    }

    private var previousText: String {
        guard let p = previousRef else { return "—" }
        switch trackingType {
        case .weightedReps, .bodyweightReps:
            let w = p.weightKg.map { String(format: "%g", $0) } ?? "0"
            let r = p.reps.map(String.init) ?? "0"
            return "\(w)×\(r)"
        case .duration:
            return "\(p.durationSec ?? 0)s"
        case .cardio:
            return "\(p.durationSec ?? 0)s"
        }
    }

    private func builtSet(primary: String, secondary: String, completed: Bool) -> WorkoutSet {
        var next = set
        next.isCompleted = completed
        switch trackingType {
        case .weightedReps, .bodyweightReps:
            // Preserve exercise-level weight set on `set.weightKg`; only update reps per row.
            next.reps = Int(primary)
        case .duration:
            next.durationSec = Int(primary)
        case .cardio:
            next.durationSec = Int(primary)
            next.distanceM = Double(secondary)
        }
        return next
    }

    private func commitValues(primary: String, secondary: String, completed: Bool) {
        onUpdate(builtSet(primary: primary, secondary: secondary, completed: completed))
    }

    private func nextSetType(_ current: SetType) -> SetType {
        switch current {
        case .working: return .warmup
        case .warmup: return .drop
        case .drop: return .failure
        case .failure: return .working
        }
    }

    private func setTypeBadge(_ type: SetType, number: Int) -> String {
        switch type {
        case .warmup: return "W"
        case .working: return "\(number)"
        case .drop: return "D"
        case .failure: return "F"
        }
    }
}

#if os(iOS) && canImport(ExercisePlayer)
private struct Active3DFollowContext: Identifiable, Sendable {
    let setId: String
    let exerciseName: String
    let exercise3DId: String
    let dataFolderURL: URL

    var id: String { setId }
}

private struct Workout3DFollowSheet: View {
    let context: Active3DFollowContext
    @Bindable var setTimer: SetActionTimerController
    let onFinishEarly: () -> Void
    let onDismissToList: () -> Void

    @State private var autoDismissTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            SetActionCountdownBar(controller: setTimer, stopOnDisappear: false)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            ScrollView {
                Exercise3DPlayerCard(
                    exercise3DId: context.exercise3DId,
                    dataFolderURL: context.dataFolderURL,
                    exerciseNameZh: context.exerciseName
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }

            HStack(spacing: 12) {
                Button {
                    onDismissToList()
                } label: {
                    Text(L10n.t("active_workout.3d_follow.back_to_list"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(AppTheme.cardBackground)
                        .foregroundStyle(.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    onFinishEarly()
                } label: {
                    Label(L10n.t("active_workout.3d_follow.finish_early"), systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(AppTheme.coralAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(AppTheme.pageBackground)
        .onChange(of: setTimer.phase) { _, newPhase in
            autoDismissTask?.cancel()
            autoDismissTask = nil
            if newPhase == .idle {
                onDismissToList()
            } else if newPhase == .finished {
                autoDismissTask = Task {
                    try? await Task.sleep(for: .milliseconds(1100))
                    guard !Task.isCancelled else { return }
                    onDismissToList()
                }
            }
        }
        .onDisappear {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        }
    }
}
#endif
