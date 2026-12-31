import SwiftUI
import CoreDomain

public struct WorkoutTabView: View {
    @Bindable public var store: AppStore
    public var onOpenAICoachPlan: (() -> Void)?

    enum SubTab: String, CaseIterable {
        case plans = "我的计划"
        case library = "697 动作库"
    }

    @State private var subTab: SubTab = .plans
    @State private var showTemplateEditor = false
    @State private var showFallbackAICoachSheet = false
    @State private var selectedHistorySession: WorkoutSession?
    @State private var pendingNewWorkoutAction: (() -> Void)?
    @State private var showReplaceActiveAlert = false
    @State private var pendingPartialResume: (template: WorkoutTemplate, items: [WorkoutTemplateItem], progress: TemplatePartialProgress)?
    @State private var pendingCompletedRestart: (template: WorkoutTemplate, items: [WorkoutTemplateItem], session: WorkoutSession)?

    public init(store: AppStore, onOpenAICoachPlan: (() -> Void)? = nil) {
        self.store = store
        self.onOpenAICoachPlan = onOpenAICoachPlan
    }

    public var body: some View {
        VStack(spacing: 10) {
            Picker("训练视图", selection: $subTab) {
                ForEach(SubTab.allCases, id: \.self) { t in
                    Text(t.rawValue).tag(t)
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
        .sheet(isPresented: $showTemplateEditor) {
            TemplateEditorSheet(store: store)
        }
        .sheet(isPresented: $showFallbackAICoachSheet) {
            AICoachWorkoutSheet(store: store, initialMode: .plan)
        }
        .sheet(item: $selectedHistorySession) { session in
            WorkoutHistoryDetailSheet(store: store, session: session)
        }
        .alert("已有进行中的训练", isPresented: $showReplaceActiveAlert) {
            Button("继续当前训练") {
                pendingNewWorkoutAction = nil
                store.isShowingActiveWorkout = true
            }
            Button("放弃旧训练并新开", role: .destructive) {
                try? store.discardActiveWorkout()
                pendingNewWorkoutAction?()
                pendingNewWorkoutAction = nil
            }
            Button("取消", role: .cancel) {
                pendingNewWorkoutAction = nil
            }
        } message: {
            Text("「\(store.activeSession?.title ?? "当前训练")」尚未结束。建议先继续完成，或放弃后再开新训练。")
        }
        .confirmationDialog(
            pendingPartialResume.map {
                "「\($0.template.name)」今日已完成 \($0.progress.completedSets)/\($0.progress.plannedSets) 组"
            } ?? "继续上次训练？",
            isPresented: Binding(
                get: { pendingPartialResume != nil },
                set: { if !$0 { pendingPartialResume = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let ctx = pendingPartialResume {
                Button("接着上次继续（剩余 \(ctx.progress.remainingSets) 组）") {
                    pendingPartialResume = nil
                    requestStartWorkout {
                        try? store.resumePartialTemplateWorkout(
                            session: ctx.progress.session,
                            template: ctx.template,
                            items: ctx.items
                        )
                    }
                }
                Button("从头重新开练") {
                    pendingPartialResume = nil
                    requestStartWorkout {
                        try? store.startWorkout(from: ctx.template, items: ctx.items)
                    }
                }
                Button("取消", role: .cancel) {
                    pendingPartialResume = nil
                }
            }
        } message: {
            Text("接着上次继续会保留已勾选的组，并自动补回剩下的未完成动作与组数。")
        }
        .confirmationDialog(
            pendingCompletedRestart.map { "「\($0.template.name)」今日已完成" } ?? "今日已完成该计划",
            isPresented: Binding(
                get: { pendingCompletedRestart != nil },
                set: { if !$0 { pendingCompletedRestart = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let ctx = pendingCompletedRestart {
                Button("查看本次记录") {
                    pendingCompletedRestart = nil
                    selectedHistorySession = ctx.session
                }
                Button("再练一次") {
                    pendingCompletedRestart = nil
                    requestStartWorkout {
                        try? store.startWorkout(from: ctx.template, items: ctx.items)
                    }
                }
                Button("取消", role: .cancel) {
                    pendingCompletedRestart = nil
                }
            }
        } message: {
            Text("你今天已经完成过这份计划，避免误触重复开练。要查看本次记录，还是再练一次？")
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
                                Text("继续训练：\(active.title)")
                                    .font(.headline)
                                Text("点击返回实时组数记录")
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
                                Text("继续训练：\(latestPartial.template.name)")
                                    .font(.headline)
                                Text("已完成 \(latestPartial.progress.completedSets)/\(latestPartial.progress.plannedSets) 组 · 点击接着上次继续")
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
                } else if let todayCompleted = store.todayCompletedWorkoutSummary() {
                    Button {
                        selectedHistorySession = todayCompleted.latestSession
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title2)
                                .foregroundStyle(AppTheme.nutritionGreen)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(todayCompleted.sessionCount > 1
                                     ? "今日已完成 \(todayCompleted.sessionCount) 次训练"
                                     : "今日训练已完成：\(todayCompleted.latestSession.title)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(Self.todayCompletionSubtitle(todayCompleted))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("查看")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.nutritionGreen)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.nutritionGreen)
                        }
                        .padding(14)
                        .background(AppTheme.nutritionGreen.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(AppTheme.nutritionGreen.opacity(0.28), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 12) {
                    Button {
                        requestStartWorkout {
                            try? store.startBlankWorkout()
                        }
                    } label: {
                        Label("开始空训练", systemImage: "bolt.fill")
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
                        Label("新建计划", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(AppTheme.cardBackground)
                            .foregroundStyle(AppTheme.coralAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    if let onOpenAICoachPlan {
                        onOpenAICoachPlan()
                    } else {
                        showFallbackAICoachSheet = true
                    }
                    Haptics.light()
                } label: {
                    HStack(spacing: 8) {
                        Label("AI 智能生成训练计划草稿", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                        if !store.isAICoachReady {
                            Text("去配置")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(AppTheme.coralAccent.opacity(0.16))
                                .clipShape(Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.coralAccent.opacity(store.isAICoachReady ? 0.12 : 0.08))
                    .foregroundStyle(AppTheme.coralAccent)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                ForEach(store.templates, id: \.0.id) { template, items in
                    let partial = store.recentPartialProgress(for: template, items: items)
                    let completedToday = partial == nil
                        ? store.todayCompletedSession(for: template, items: items)
                        : nil
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(template.name)
                                        .font(.headline)
                                    if template.isStarter {
                                        Text("内置")
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.coralAccent.opacity(0.14))
                                            .foregroundStyle(AppTheme.coralAccent)
                                            .clipShape(Capsule())
                                    }
                                    if let partial {
                                        Text("已完成 \(partial.completedSets)/\(partial.plannedSets) 组")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AppTheme.nutritionAmber.opacity(0.18))
                                            .foregroundStyle(AppTheme.nutritionAmber)
                                            .clipShape(Capsule())
                                    } else if completedToday != nil {
                                        HStack(spacing: 3) {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 9, weight: .bold))
                                            Text("今日已完成")
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(AppTheme.nutritionGreen.opacity(0.16))
                                        .foregroundStyle(AppTheme.nutritionGreen)
                                        .clipShape(Capsule())
                                    }
                                }
                                if let notes = template.notes, !notes.isEmpty {
                                    Text(notes)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(partial != nil ? "继续" : (completedToday != nil ? "再练" : "开练")) {
                                if let partial {
                                    pendingPartialResume = (template, items, partial)
                                } else if let completedToday {
                                    pendingCompletedRestart = (template, items, completedToday)
                                } else {
                                    requestStartWorkout {
                                        try? store.startWorkout(from: template, items: items)
                                    }
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                partial != nil
                                    ? AppTheme.nutritionAmber
                                    : (completedToday != nil
                                       ? AppTheme.nutritionGreen.opacity(0.15)
                                       : AppTheme.coralAccent)
                            )
                            .foregroundStyle(completedToday != nil ? AppTheme.nutritionGreen : .white)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }

                        Text("\(items.count) 个动作")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .pulseCard()
                }

                if !store.recentCompletedSessions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("最近训练记录")
                                .font(.headline)
                            Spacer()
                            Text("点击查看或补录")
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
                                        HStack(spacing: 6) {
                                            Text(session.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            if store.isSessionToday(session) {
                                                Text("今日")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(AppTheme.nutritionGreen.opacity(0.16))
                                                    .foregroundStyle(AppTheme.nutritionGreen)
                                                    .clipShape(Capsule())
                                            }
                                        }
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

    private static func todayCompletionSubtitle(_ summary: TodayWorkoutCompletionSummary) -> String {
        var parts = ["约 \(summary.totalDurationMinutes) 分钟", "\(summary.totalCompletedSets) 组"]
        if summary.totalVolumeKg > 0 {
            parts.append("\(Int(summary.totalVolumeKg.rounded())) kg")
        }
        return parts.joined(separator: " · ")
    }

    private static func sessionSubtitle(_ session: WorkoutSession) -> String {
        let start = Date(timeIntervalSince1970: Double(session.startedAt) / 1000.0)
        let dateStr = DateKey.from(start, timeZone: StatsTimeZone.resolvedTimeZone())
        if let ended = session.endedAt {
            let mins = max(1, Int((ended - session.startedAt) / 60_000))
            return "\(dateStr) · 约 \(mins) 分钟"
        }
        return dateStr
    }
}

struct WorkoutHistoryDetailSheet: View {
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
                            Label(DateKey.from(start, timeZone: store.statsTimeZone), systemImage: "calendar")
                            if let ended = session.endedAt {
                                let mins = max(1, Int((ended - session.startedAt) / 60_000))
                                Label("\(mins) 分钟", systemImage: "clock")
                            }
                            if session.totalVolumeKg > 0 {
                                Label("\(Int(session.totalVolumeKg.rounded())) kg", systemImage: "scalemass")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        if let notes = session.notes, !notes.isEmpty {
                            Text("备注：\(notes)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .pulseCard()

                    if groups.isEmpty {
                        Text("本次训练暂无已完成的组记录。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.exercise.nameZh)
                                    .font(.headline)
                                ForEach(group.sets) { set in
                                    HStack {
                                        Text("第 \(set.setNumber) 组")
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
                                store.activeSession == nil ? "继续编辑 / 补录组数" : "请先结束当前进行中的训练",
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
                            Label("删除这条训练记录", systemImage: "trash")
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
            .navigationTitle("训练记录详情")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("删除这条训练记录？", isPresented: $showDeleteAlert) {
                Button("删除", role: .destructive) {
                    try? store.deleteWorkoutSession(id: session.id)
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后该次训练的容量和肌群记录将不再计入统计。")
            }
        }
    }

    private static func setSummary(_ set: WorkoutSet, type: ExerciseTrackingType) -> String {
        switch type {
        case .weightedReps, .bodyweightReps:
            let w = set.weightKg.map { String(format: "%g kg", $0) } ?? "自重"
            let r = set.reps.map { "\($0) 次" } ?? "—"
            return "\(w) × \(r)"
        case .duration:
            return "\(set.durationSec ?? 0) 秒"
        case .cardio:
            let sec = set.durationSec ?? 0
            if let dist = set.distanceM, dist > 0 {
                return "\(sec) 秒 · \(String(format: "%g", dist)) 米"
            }
            return "\(sec) 秒"
        }
    }
}
