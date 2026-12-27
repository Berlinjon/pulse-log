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
    @State private var showAddExerciseSheet = false
    @State private var detailExercise: Exercise?
    @State private var notes: String = ""
    @State private var showIncompleteFinishDialog = false
    @State private var showEmptyFinishAlert = false
    @State private var showDiscardAlert = false
    @State private var setTimer = SetActionTimerController()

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
                SetActionCountdownBar(controller: setTimer)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)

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
            .navigationTitle(store.activeSession?.title ?? L10n.t("active_workout.default_title"))
            .onAppear {
                if notes.isEmpty, let existingNotes = store.activeSession?.notes {
                    notes = existingNotes
                }
                setTimer.onAutoCompleteSet = { completedSetId in
                    completeSetById(completedSetId)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("active_workout.collapse")) {
                        store.isShowingActiveWorkout = false
                    }
                }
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
        }
    }

    private func exerciseCard(_ group: ActiveWorkoutExerciseGroup) -> some View {
        let cols = WorkoutTrackingColumns.spec(for: group.exercise.trackingType)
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
                Text(L10n.t("workout.col.prev")).frame(width: 68, alignment: .leading)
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
                InlineSetRow(
                    set: set,
                    trackingType: group.exercise.trackingType,
                    previousRef: prev,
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
            return
        }

        // Start countdown for this set (right circle remains unchanged until finish or early tap)
        setTimer.start(exercise: exercise, set: set)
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

private struct InlineSetRow: View {
    let set: WorkoutSet
    let trackingType: ExerciseTrackingType
    let previousRef: WorkoutSet?
    let onUpdate: (WorkoutSet) -> Void
    let onCircleTap: (WorkoutSet) -> Void

    @State private var primaryText: String
    @State private var secondaryText: String

    init(
        set: WorkoutSet,
        trackingType: ExerciseTrackingType,
        previousRef: WorkoutSet?,
        onUpdate: @escaping (WorkoutSet) -> Void,
        onCircleTap: @escaping (WorkoutSet) -> Void
    ) {
        self.set = set
        self.trackingType = trackingType
        self.previousRef = previousRef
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

            Text(previousText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .leading)

            TextField("-", text: $primaryText)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .multilineTextAlignment(.center)
                .textFieldStyle(.roundedBorder)
                .onChange(of: primaryText) { _, newValue in
                    commitValues(primary: newValue, secondary: secondaryText, completed: set.isCompleted)
                }

            if trackingType == .cardio {
                TextField("-", text: $secondaryText)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: secondaryText) { _, newValue in
                        commitValues(primary: primaryText, secondary: newValue, completed: set.isCompleted)
                    }
            }

            Button {
                onCircleTap(builtSet(primary: primaryText, secondary: secondaryText, completed: set.isCompleted))
            } label: {
                Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(set.isCompleted ? AppTheme.nutritionGreen : .secondary)
                    .frame(width: 40)
            }
            .buttonStyle(.plain)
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
