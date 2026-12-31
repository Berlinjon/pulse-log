import SwiftUI
import CoreDomain
#if canImport(UIKit)
import UIKit
#endif

public struct DashboardView: View {
    @Bindable public var store: AppStore
    public var onSwitchToNutrition: () -> Void
    public var onSwitchToWorkout: () -> Void
    public var onOpenSettings: (() -> Void)?
    public var onOpenAICoach: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var showOnboarding = false
    @State private var showWeightSheet = false
    @State private var showSleepSheet = false
    @State private var selectedCompletedSession: WorkoutSession?

    public init(
        store: AppStore,
        onSwitchToNutrition: @escaping () -> Void,
        onSwitchToWorkout: @escaping () -> Void,
        onOpenSettings: (() -> Void)? = nil,
        onOpenAICoach: (() -> Void)? = nil
    ) {
        self.store = store
        self.onSwitchToNutrition = onSwitchToNutrition
        self.onSwitchToWorkout = onSwitchToWorkout
        self.onOpenSettings = onOpenSettings
        self.onOpenAICoach = onOpenAICoach
    }

    private var todayHeaderDateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 · EEEE"
        return formatter.string(from: Date())
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                todayHeaderRow

                if let importMsg = store.lastShortcutsImportBanner {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(AppTheme.nutritionGreen)
                        Text(importMsg)
                            .font(.caption.weight(.medium))
                        Spacer()
                        Button {
                            store.lastShortcutsImportBanner = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .pulseCard()
                }

                if !store.userProfile.onboardingDismissed {
                    onboardingBanner
                }

                calorieCard
                quickWaterCard
                workoutCard
                vitalsRow
                pedometerCard

                if !store.todayExternalActivities.isEmpty {
                    externalActivitiesBanner
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(AppTheme.pageBackground)
        .sheet(isPresented: $showOnboarding) {
            OnboardingTargetsSheet(store: store)
        }
        .sheet(isPresented: $showWeightSheet) {
            QuickWeightSheet(store: store)
        }
        .sheet(isPresented: $showSleepSheet) {
            QuickSleepSheet(store: store)
        }
        .sheet(item: $selectedCompletedSession) { session in
            WorkoutHistoryDetailSheet(store: store, session: session)
        }
    }

    private var todayHeaderRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("今日")
                    .font(.largeTitle.bold())
                Text(todayHeaderDateText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: store.currentStreakDays > 0 ? "flame.fill" : "flame")
                    .font(.caption.bold())
                Text(store.currentStreakDays > 0 ? "连续 \(store.currentStreakDays) 天" : "开启打卡")
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(store.currentStreakDays > 0 ? AppTheme.coralAccent.opacity(0.14) : AppTheme.subtleFill)
            .foregroundStyle(store.currentStreakDays > 0 ? AppTheme.coralAccent : .secondary)
            .clipShape(Capsule())

            if let onOpenAICoach {
                Button {
                    onOpenAICoach()
                    Haptics.light()
                } label: {
                    Image(systemName: "sparkles")
                        .font(.body)
                        .foregroundStyle(store.isAICoachReady ? AppTheme.coralAccent : .secondary)
                        .frame(width: 34, height: 34)
                        .background(
                            store.isAICoachReady
                                ? AppTheme.coralAccent.opacity(0.12)
                                : AppTheme.cardBackground
                        )
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("AI 教练")
            }

            if let onOpenSettings {
                Button {
                    onOpenSettings()
                    Haptics.light()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(AppTheme.cardBackground)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private var onboardingBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("30 秒定制你的专属目标", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Button {
                    try? store.dismissOnboarding()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Text("填写身高体重与目标方向，自动计算每日推荐热量，并可按需关联 Apple Health 同步体重与睡眠。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                showOnboarding = true
            } label: {
                Text("立即设置")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppTheme.coralAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .pulseCard()
    }

    private var calorieCard: some View {
        Button(action: onSwitchToNutrition) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("今日热量")
                        .font(.headline)
                    Spacer()
                    Text("固定目标 · 点击记餐")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 20) {
                    ZStack {
                        let ratio = Double(store.todaySummary.totalKcal) / Double(max(1, store.todaySummary.targetKcal))
                        RingProgressView(progress: ratio, lineWidth: 12, color: AppTheme.coralAccent)
                            .frame(width: 96, height: 96)
                        VStack(spacing: 2) {
                            Text("\(max(0, store.todaySummary.remainingKcal))")
                                .font(.title3.bold().monospacedDigit())
                            Text(store.todaySummary.remainingKcal >= 0 ? "还可摄入" : "已超出")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(spacing: 8) {
                        HStack {
                            Text("已摄入 \(store.todaySummary.totalKcal) / \(store.todaySummary.targetKcal) kcal")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                            Spacer()
                        }
                        MacroProgressBar(
                            label: "蛋白质",
                            current: store.todaySummary.totalProteinG,
                            target: store.userProfile.proteinTargetG,
                            color: AppTheme.coralAccent
                        )
                        MacroProgressBar(
                            label: "碳水",
                            current: store.todaySummary.totalCarbsG,
                            target: store.userProfile.carbsTargetG,
                            color: AppTheme.nutritionAmber
                        )
                        MacroProgressBar(
                            label: "脂肪",
                            current: store.todaySummary.totalFatG,
                            target: store.userProfile.fatTargetG,
                            color: AppTheme.nutritionGreen
                        )
                    }
                }
            }
            .pulseCard()
        }
        .buttonStyle(.plain)
    }

    private var quickWaterCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("今日饮水", systemImage: "drop.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.waterBlue)
                Spacer()
                Text("\(store.todayWaterMl) / \(store.userProfile.dailyWaterMlTarget) ml")
                    .font(.subheadline.bold().monospacedDigit())
            }

            GeometryReader { geo in
                let ratio = min(1.0, Double(store.todayWaterMl) / Double(max(1, store.userProfile.dailyWaterMlTarget)))
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.waterBlue.opacity(0.16))
                    Capsule()
                        .fill(AppTheme.waterBlue)
                        .frame(width: geo.size.width * ratio)
                        .animation(.easeOut(duration: 0.25), value: ratio)
                }
            }
            .frame(height: 8)

            HStack(spacing: 10) {
                ForEach([200, 250, 500], id: \.self) { ml in
                    Button {
                        try? store.addQuickWater(ml)
                    } label: {
                        Text("+\(ml)ml")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppTheme.waterBlue.opacity(0.14))
                            .foregroundStyle(AppTheme.waterBlue)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    try? store.undoLatestWater()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(AppTheme.subtleFill)
                        .foregroundStyle(.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(store.todayWaterMl == 0)
            }
        }
        .pulseCard()
    }

    private var workoutCard: some View {
        let latestPartial = store.activeSession == nil ? store.latestPartialProgress() : nil
        let todayCompleted = (store.activeSession == nil && latestPartial == nil)
            ? store.todayCompletedWorkoutSummary()
            : nil

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let todayCompleted {
                    Label("今日训练", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(AppTheme.nutritionGreen)
                    Text(todayCompleted.sessionCount > 1 ? "今日已完成 \(todayCompleted.sessionCount) 次" : "今日已完成")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(AppTheme.nutritionGreen.opacity(0.16))
                        .foregroundStyle(AppTheme.nutritionGreen)
                        .clipShape(Capsule())
                } else {
                    Label("今日训练", systemImage: "dumbbell.fill")
                        .font(.headline)
                        .foregroundStyle(AppTheme.coralAccent)
                }
                Spacer()
                Button("全部计划", action: onSwitchToWorkout)
                    .font(.caption)
            }

            if let active = store.activeSession {
                Button {
                    try? store.resumeActiveOrLatestPartialWorkout()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正在进行：\(active.title)")
                                .font(.subheadline.weight(.semibold))
                            Text("点击返回记录组数与计时")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                    }
                    .padding(12)
                    .background(AppTheme.coralAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let latestPartial {
                Button {
                    try? store.resumeActiveOrLatestPartialWorkout()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("继续训练：\(latestPartial.template.name)")
                                .font(.subheadline.weight(.semibold))
                            Text("已完成 \(latestPartial.progress.completedSets)/\(latestPartial.progress.plannedSets) 组 · 点击接着上次继续")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        Spacer()
                        Image(systemName: "play.circle.fill")
                            .font(.title2)
                    }
                    .padding(12)
                    .background(AppTheme.coralAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let todayCompleted {
                Button {
                    selectedCompletedSession = todayCompleted.latestSession
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title2)
                            .foregroundStyle(AppTheme.nutritionGreen)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(todayCompleted.latestSession.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(Self.todayCompletionSubtitle(todayCompleted))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("查看记录")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.nutritionGreen.opacity(0.16))
                            .foregroundStyle(AppTheme.nutritionGreen)
                            .clipShape(Capsule())
                    }
                    .padding(12)
                    .background(AppTheme.nutritionGreen.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(AppTheme.nutritionGreen.opacity(0.26), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let first = store.templates.first {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(first.0.name)
                            .font(.subheadline.weight(.semibold))
                        Text("\(first.1.count) 个动作 · 含 16 肌群高亮指导")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("开始训练") {
                        try? store.startWorkout(from: first.0, items: first.1)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(AppTheme.coralAccent)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
            }
        }
        .pulseCard()
    }

    private static func todayCompletionSubtitle(_ summary: TodayWorkoutCompletionSummary) -> String {
        var parts = ["约 \(summary.totalDurationMinutes) 分钟", "\(summary.totalCompletedSets) 组"]
        if summary.totalVolumeKg > 0 {
            parts.append("\(Int(summary.totalVolumeKg.rounded())) kg")
        }
        return parts.joined(separator: " · ")
    }

    private var vitalsRow: some View {
        HStack(spacing: 12) {
            Button {
                showWeightSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label("最新体重", systemImage: "scalemass.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let weight = store.latestWeightKg {
                        Text(String(format: "%.1f kg", weight))
                            .font(.title3.bold().monospacedDigit())
                        if let bmi = store.latestBMI {
                            HStack(spacing: 5) {
                                Text("BMI \(bmi.formattedValue)")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                BMIStatusPill(category: bmi.category)
                            }
                        } else {
                            Text("补填身高即可算 BMI")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let prev = store.previousWeightKg {
                            let diff = weight - prev
                            Text(String(format: "%+.1f kg 较上次", diff))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if store.latestBMI != nil {
                            Text("点击补录")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("未记录")
                            .font(.title3.bold())
                        Text("点击手动录入")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .pulseCard()
            }
            .buttonStyle(.plain)

            Button {
                showSleepSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label("昨晚睡眠", systemImage: "moon.zzz.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.sleepIndigo)
                    if let sleep = store.latestSleepLog {
                        let hrs = sleep.totalMinutes / 60
                        let mins = sleep.totalMinutes % 60
                        Text("\(hrs)h \(mins)m")
                            .font(.title3.bold().monospacedDigit())
                        Text(sleepSourceLabel(sleep.source))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("未记录")
                            .font(.title3.bold())
                        Text("点击手动录入")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .pulseCard()
            }
            .buttonStyle(.plain)
        }
    }

    private var pedometerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("今日步数与日常活动", systemImage: "figure.walk")
                    .font(.headline)
                    .foregroundStyle(AppTheme.nutritionGreen)
                Spacer()
                Button {
                    Task { await store.connectAndSyncHealthKit() }
                } label: {
                    if store.isSyncingHealth {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.small)
                            Text("同步中")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Label("同步", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                }
                .disabled(store.isSyncingHealth)
                .buttonStyle(.plain)
            }

            if let ped = store.todayPedometer {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ped.steps)")
                            .font(.title2.bold().monospacedDigit())
                        Text("今日步数")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.2f km", ped.distanceM / 1000.0))
                            .font(.title3.bold().monospacedDigit())
                        Text("步行/慢跑距离")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let floors = ped.floorsAscended {
                        Divider().frame(height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(floors) 层")
                                .font(.title3.bold().monospacedDigit())
                            Text("已爬楼层")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
            } else {
                Text("连接 iPhone 运动协处理器自动读取步数、距离及步行/慢跑/骑行（免费账号真机可用，也可在设置里用快捷指令同步游泳与睡眠）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 6) {
                Image(systemName: store.isMotionPermissionDenied || store.healthSyncDidFail
                      ? "exclamationmark.triangle.fill"
                      : (store.lastHealthSyncAt != nil ? "checkmark.circle.fill" : "info.circle"))
                    .font(.caption2)
                    .foregroundStyle(
                        store.isMotionPermissionDenied || store.healthSyncDidFail
                            ? AppTheme.nutritionAmber
                            : (store.lastHealthSyncAt != nil ? AppTheme.nutritionGreen : .secondary)
                    )
                Text(store.healthSyncStatusText)
                    .font(.caption2)
                    .foregroundStyle(
                        store.isMotionPermissionDenied || store.healthSyncDidFail
                            ? AppTheme.coralAccent
                            : .secondary
                    )
                    .lineLimit(2)
                Spacer(minLength: 4)
                if let timeText = store.lastHealthSyncFormatted {
                    Text("上次同步 \(timeText)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if store.isMotionPermissionDenied {
                Button {
                    openSystemAppSettings()
                } label: {
                    Label("前往系统设置开启「运动与健身」权限", systemImage: "gearshape.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(AppTheme.coralAccent.opacity(0.14))
                        .foregroundStyle(AppTheme.coralAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .pulseCard()
    }

    private func openSystemAppSettings() {
        #if canImport(UIKit)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
        #endif
    }

    private func sleepSourceLabel(_ source: String) -> String {
        switch source {
        case "healthkit": return "来自 Apple Health"
        case "shortcuts": return "来自快捷指令 / 健康"
        default: return "手动记录"
        }
    }

    private func activitySourceBadge(_ source: String) -> String {
        switch source {
        case "coremotion": return "协处理器"
        case "shortcuts": return "快捷指令"
        case "healthkit": return "健康"
        default: return source
        }
    }

    private var externalActivitiesBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("iPhone 运动记录参考", systemImage: "figure.run")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(store.todayExternalActivities) { act in
                HStack(spacing: 6) {
                    Text(act.activityType)
                        .font(.subheadline.weight(.medium))
                    Text(activitySourceBadge(act.source))
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.subtleFill)
                        .foregroundStyle(.secondary)
                        .clipShape(Capsule())
                    Spacer()
                    Text("\(max(1, act.durationSec / 60)) 分钟")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let dist = act.distanceM, dist > 0 {
                        let distLabel = dist >= 1000
                            ? String(format: "%.2f km", dist / 1000.0)
                            : "\(Int(dist.rounded())) m"
                        Text("· \(distLabel)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if let kcal = act.activeKcal {
                        Text("· \(kcal) kcal")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text("仅作展示参考，不计入力量容量，也不追加饮食热量额度。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .pulseCard()
    }
}
