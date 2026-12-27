import SwiftUI
import CoreDomain
import MoveKitCatalog

public struct WorkoutTabView: View {
    @Bindable public var store: AppStore

    enum SubTab: String, CaseIterable {
        case plans
        case library

        var title: String {
            switch self {
            case .plans: return L10n.t("workout.subtab.plans")
            case .library: return L10n.t("workout.subtab.library")
            }
        }
    }

    @State private var subTab: SubTab = .plans
    @State private var showTemplateEditor = false
    @State private var showAICoachSheet = false
    @State private var aiCoachEnabled = AICoachConfigStore.load().isEnabled
    @State private var selectedHistorySession: WorkoutSession?
    @State private var pendingNewWorkoutAction: (() -> Void)?
    @State private var showReplaceActiveAlert = false
    @State private var pendingPartialResume: (template: WorkoutTemplate, items: [WorkoutTemplateItem], progress: TemplatePartialProgress)?

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 10) {
            Picker(L10n.t("workout.subtab.picker"), selection: $subTab) {
                ForEach(SubTab.allCases, id: \.self) { t in
                    Text(t.title).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            switch subTab {
            case .plans:
                plansView
            case .library:
                ExerciseLibraryView(store: store, onSelectForActiveSession: nil)
            }
        }
        .background(AppTheme.pageBackground)
        .onAppear {
            aiCoachEnabled = AICoachConfigStore.load().isEnabled
        }
        .sheet(isPresented: $showTemplateEditor) {
            TemplateEditorSheet(store: store)
        }
        .sheet(isPresented: $showAICoachSheet) {
            AICoachWorkoutSheet(store: store)
        }
        .sheet(item: $selectedHistorySession) { session in
            WorkoutHistoryDetailSheet(store: store, session: session)
        }
        .alert(L10n.t("workout.alert.active_exists.title"), isPresented: $showReplaceActiveAlert) {
            Button(L10n.t("workout.alert.active_exists.continue")) {
                pendingNewWorkoutAction = nil
                store.isShowingActiveWorkout = true
            }
            Button(L10n.t("workout.alert.active_exists.discard_and_new"), role: .destructive) {
                try? store.discardActiveWorkout()
                pendingNewWorkoutAction?()
                pendingNewWorkoutAction = nil
            }
            Button(L10n.t("common.cancel"), role: .cancel) {
                pendingNewWorkoutAction = nil
            }
        } message: {
            Text(L10n.f("workout.alert.active_exists.message", store.activeSession?.title ?? L10n.t("workout.current_workout")))
        }
        .confirmationDialog(
            pendingPartialResume.map {
                L10n.f(
                    "workout.partial.dialog_title",
                    LocalizedCatalog.shared.localizedTemplateName(for: $0.template),
                    $0.progress.completedSets,
                    $0.progress.plannedSets
                )
            } ?? L10n.t("workout.partial.dialog_fallback"),
            isPresented: Binding(
                get: { pendingPartialResume != nil },
                set: { if !$0 { pendingPartialResume = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let ctx = pendingPartialResume {
                Button(L10n.f("workout.partial.resume_remaining", ctx.progress.remainingSets)) {
                    pendingPartialResume = nil
                    requestStartWorkout {
                        try? store.resumePartialTemplateWorkout(
                            session: ctx.progress.session,
                            template: ctx.template,
                            items: ctx.items
                        )
                    }
                }
                Button(L10n.t("workout.partial.start_fresh")) {
                    pendingPartialResume = nil
                    requestStartWorkout {
                        try? store.startWorkout(from: ctx.template, items: ctx.items)
                    }
                }
                Button(L10n.t("common.cancel"), role: .cancel) {
                    pendingPartialResume = nil
                }
            }
        } message: {
            Text(L10n.t("workout.partial.dialog_message"))
        }
    }

    private func requestStartWorkout(_ startAction: @escaping () -> Void) {
        if store.activeSession != nil {
            pendingNewWorkoutAction = startAction
            showReplaceActiveAlert = true
        } else {
            startAction()
        }
    }

    private var plansView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let active = store.activeSession {
                    Button {
                        try? store.resumeActiveOrLatestPartialWorkout()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.f("dashboard.workout.continue", active.title))
                                    .font(.headline)
                                Text(L10n.t("workout.banner.tap_to_return"))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                        }
                        .padding(16)
                        .background(AppTheme.coralAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if let latestPartial = store.latestPartialProgress() {
                    Button {
                        try? store.resumeActiveOrLatestPartialWorkout()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.f("dashboard.workout.continue", LocalizedCatalog.shared.localizedTemplateName(for: latestPartial.template)))
                                    .font(.headline)
                                Text(L10n.f("dashboard.workout.partial_sets", latestPartial.progress.completedSets, latestPartial.progress.plannedSets))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            Spacer()
                            Image(systemName: "play.fill")
                        }
                        .padding(16)
                        .background(AppTheme.coralAccent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 12) {
                    Button {
                        requestStartWorkout {
                            try? store.startBlankWorkout()
                        }
                    } label: {
                        Label(L10n.t("workout.action.start_blank"), systemImage: "bolt.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        showTemplateEditor = true
                    } label: {
                        Label(L10n.t("workout.action.new_plan"), systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.cardBackground)
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if aiCoachEnabled {
                    Button {
                        showAICoachSheet = true
                    } label: {
                        Label(L10n.t("workout.action.ai_generate"), systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppTheme.coralAccent.opacity(0.12))
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(store.templates, id: \.0.id) { template, items in
                    let partial = store.recentPartialProgress(for: template, items: items)
                    let displayName = LocalizedCatalog.shared.localizedTemplateName(for: template)
                    let displayNotes = LocalizedCatalog.shared.localizedTemplateNotes(for: template)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(displayName)
                                        .font(.headline)
                                    if template.isStarter {
                                        Text(L10n.t("workout.badge.starter"))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.coralAccent.opacity(0.14))
                                            .foregroundStyle(AppTheme.coralAccent)
                                            .clipShape(Capsule())
                                    }
                                    if let partial {
                                        Text(L10n.f("workout.badge.partial_sets", partial.completedSets, partial.plannedSets))
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.nutritionAmber.opacity(0.18))
                                            .foregroundStyle(AppTheme.nutritionAmber)
                                            .clipShape(Capsule())
                                    }
                                }
                                if let notes = displayNotes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(partial != nil ? L10n.t("workout.button.resume") : L10n.t("workout.button.start")) {
                                if let partial {
                                    pendingPartialResume = (template, items, partial)
                                } else {
                                    requestStartWorkout {
                                        try? store.startWorkout(from: template, items: items)
                                    }
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(partial != nil ? AppTheme.nutritionAmber : AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }

                        Text(L10n.f("workout.template.exercise_count", items.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .pulseCard()
                }

                if !store.recentCompletedSessions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(L10n.t("workout.history.title"))
                                .font(.headline)
                            Spacer()
                            Text(L10n.t("workout.history.hint"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 6)

                        ForEach(store.recentCompletedSessions.prefix(10)) { session in
                            Button {
                                selectedHistorySession = session
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(session.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(Self.sessionSubtitle(session))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if session.totalVolumeKg > 0 {
                                        Text("\(Int(session.totalVolumeKg.rounded())) kg")
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(AppTheme.coralAccent)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .pulseCard()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private static func sessionSubtitle(_ session: WorkoutSession) -> String {
        let start = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
        let dateStr = DateKey.from(start)
        if let ended = session.endedAt {
            let mins = max(1, Int((ended - session.startedAt) / 60_000))
            return L10n.f("workout.history.subtitle_duration", dateStr, mins)
        }
        return dateStr
    }
}

private struct WorkoutHistoryDetailSheet: View {
    @Bindable var store: AppStore
    let session: WorkoutSession
    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteAlert = false

    private var groups: [ActiveWorkoutExerciseGroup] {
        store.fetchSessionDetail(sessionId: session.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(session.title)
                            .font(.title3.bold())
                        HStack(spacing: 12) {
                            let start = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
                            Label(DateKey.from(start), systemImage: "calendar")
                            if let ended = session.endedAt {
                                let mins = max(1, Int((ended - session.startedAt) / 60_000))
                                Label(L10n.f("common.minutes_short", mins), systemImage: "clock")
                            }
                            if session.totalVolumeKg > 0 {
                                Label("\(Int(session.totalVolumeKg.rounded())) kg", systemImage: "scalemass")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        if let notes = session.notes, !notes.isEmpty {
                            Text(L10n.f("workout.history.notes_prefix", notes))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .pulseCard()

                    if groups.isEmpty {
                        Text(L10n.t("workout.history.empty_sets"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.exercise.localizedName())
                                    .font(.headline)
                                ForEach(group.sets) { set in
                                    HStack {
                                        Text(L10n.f("workout.set_number", set.setNumber))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 56, alignment: .leading)
                                        Text(Self.setSummary(set, type: group.exercise.trackingType))
                                            .font(.subheadline.monospacedDigit())
                                        Spacer()
                                        if set.isCompleted {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(AppTheme.nutritionGreen)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .pulseCard()
                        }
                    }

                    VStack(spacing: 10) {
                        Button {
                            try? store.reopenWorkoutSession(session)
                            dismiss()
                        } label: {
                            Label(
                                store.activeSession == nil ? L10n.t("workout.history.reopen") : L10n.t("workout.history.finish_active_first"),
                                systemImage: "pencil.circle.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(store.activeSession == nil ? AppTheme.coralAccent : AppTheme.subtleFill)
                            .foregroundStyle(store.activeSession == nil ? .white : .secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.activeSession != nil)

                        Button(role: .destructive) {
                            showDeleteAlert = true
                        } label: {
                            Label(L10n.t("workout.history.delete_button"), systemImage: "trash")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(AppTheme.cardBackground)
                                .foregroundStyle(.red)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(L10n.t("workout.history.detail_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.close")) { dismiss() }
                }
            }
            .alert(L10n.t("workout.history.delete_confirm_title"), isPresented: $showDeleteAlert) {
                Button(L10n.t("common.delete"), role: .destructive) {
                    try? store.deleteWorkoutSession(id: session.id)
                    dismiss()
                }
                Button(L10n.t("common.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.t("workout.history.delete_confirm_message"))
            }
        }
    }

    private static func setSummary(_ set: WorkoutSet, type: ExerciseTrackingType) -> String {
        switch type {
        case .weightedReps, .bodyweightReps:
            let w = set.weightKg.map { String(format: "%g kg", $0) } ?? L10n.t("workout.bodyweight")
            let r = set.reps.map { L10n.f("workout.reps_value", $0) } ?? "—"
            return "\(w) × \(r)"
        case .duration:
            return L10n.f("workout.seconds_value", set.durationSec ?? 0)
        case .cardio:
            let sec = set.durationSec ?? 0
            if let dist = set.distanceM, dist > 0 {
                return L10n.f("workout.cardio_sec_dist", sec, String(format: "%g", dist))
            }
            return L10n.f("workout.seconds_value", sec)
        }
    }
}
