import SwiftUI
import CoreDomain
import MoveKitCatalog
import HealthBridge
#if canImport(UIKit)
import UIKit
#endif

public struct DashboardView: View {
    @Bindable public var store: AppStore
    public var onSwitchToNutrition: () -> Void
    public var onSwitchToWorkout: () -> Void
    public var onOpenSettings: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @State private var showOnboarding = false
    @State private var showWeightSheet = false
    @State private var showSleepSheet = false

    public init(
        store: AppStore,
        onSwitchToNutrition: @escaping () -> Void,
        onSwitchToWorkout: @escaping () -> Void,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self.store = store
        self.onSwitchToNutrition = onSwitchToNutrition
        self.onSwitchToWorkout = onSwitchToWorkout
        self.onOpenSettings = onOpenSettings
    }

    private var todayHeaderDateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: AppLanguage.current.rawValue)
        formatter.dateFormat = L10n.t("dashboard.date_format")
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
    }

    private var todayHeaderRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("tab.today"))
                    .font(.largeTitle.bold())
                Text(todayHeaderDateText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 5) {
                Image(systemName: store.currentStreakDays > 0 ? "flame.fill" : "flame")
                    .font(.caption.bold())
                Text(store.currentStreakDays > 0 ? L10n.f("dashboard.streak_days", store.currentStreakDays) : L10n.t("dashboard.start_streak"))
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(store.currentStreakDays > 0 ? AppTheme.coralAccent.opacity(0.14) : AppTheme.subtleFill)
            .foregroundStyle(store.currentStreakDays > 0 ? AppTheme.coralAccent : .secondary)
            .clipShape(Capsule())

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
                Label(L10n.t("dashboard.onboarding.title"), systemImage: "sparkles")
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
            Text(L10n.t("dashboard.onboarding.body"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                showOnboarding = true
            } label: {
                Text(L10n.t("dashboard.onboarding.cta"))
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
                    Text(L10n.t("dashboard.calories.title"))
                        .font(.headline)
                    Spacer()
                    Text(L10n.t("dashboard.calories.subtitle"))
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
                            Text(store.todaySummary.remainingKcal >= 0 ? L10n.t("dashboard.calories.remaining") : L10n.t("dashboard.calories.over"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(spacing: 8) {
                        HStack {
                            Text(L10n.f("nutrition.intake_progress", store.todaySummary.totalKcal, store.todaySummary.targetKcal))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                            Spacer()
                        }
                        MacroProgressBar(
                            label: L10n.t("macro.protein_full"),
                            current: store.todaySummary.totalProteinG,
                            target: store.userProfile.proteinTargetG,
                            color: AppTheme.coralAccent
                        )
                        MacroProgressBar(
                            label: L10n.t("macro.carbs"),
                            current: store.todaySummary.totalCarbsG,
                            target: store.userProfile.carbsTargetG,
                            color: AppTheme.nutritionAmber
                        )
                        MacroProgressBar(
                            label: L10n.t("macro.fat"),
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
                Label(L10n.t("dashboard.water.title"), systemImage: "drop.fill")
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.t("dashboard.workout.title"), systemImage: "dumbbell.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                Button(L10n.t("dashboard.workout.all_plans"), action: onSwitchToWorkout)
                    .font(.caption)
            }

            if let active = store.activeSession {
                Button {
                    try? store.resumeActiveOrLatestPartialWorkout()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.f("dashboard.workout.in_progress", active.title))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.t("dashboard.workout.tap_to_resume"))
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
            } else if let latestPartial = store.latestPartialProgress() {
                Button {
                    try? store.resumeActiveOrLatestPartialWorkout()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.f("dashboard.workout.continue", LocalizedCatalog.shared.localizedTemplateName(for: latestPartial.template)))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.f("dashboard.workout.partial_sets", latestPartial.progress.completedSets, latestPartial.progress.plannedSets))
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
            } else if let first = store.templates.first {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LocalizedCatalog.shared.localizedTemplateName(for: first.0))
                            .font(.subheadline.weight(.semibold))
                        Text(L10n.f("dashboard.workout.template_meta", first.1.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.t("dashboard.workout.start")) {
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

    private var vitalsRow: some View {
        HStack(spacing: 12) {
            Button {
                showWeightSheet = true
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label(L10n.t("dashboard.weight.title"), systemImage: "scalemass.fill")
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
                            Text(L10n.t("dashboard.weight.add_height_for_bmi"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let prev = store.previousWeightKg {
                            let diff = weight - prev
                            Text(L10n.f("dashboard.weight.delta_prev", diff))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if store.latestBMI != nil {
                            Text(L10n.t("dashboard.weight.tap_to_log"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(L10n.t("common.not_recorded"))
                            .font(.title3.bold())
                        Text(L10n.t("dashboard.tap_manual_log"))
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
                    Label(L10n.t("dashboard.sleep.title"), systemImage: "moon.zzz.fill")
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
                        Text(L10n.t("common.not_recorded"))
                            .font(.title3.bold())
                        Text(L10n.t("dashboard.tap_manual_log"))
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
                Label(L10n.t("dashboard.steps.title"), systemImage: "figure.walk")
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
                            Text(L10n.t("dashboard.steps.syncing"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Label(L10n.t("dashboard.steps.sync"), systemImage: "arrow.clockwise")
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
                        Text(L10n.t("dashboard.steps.today_label"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Divider().frame(height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.2f km", ped.distanceM / 1000.0))
                            .font(.title3.bold().monospacedDigit())
                        Text(L10n.t("dashboard.steps.distance_label"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let floors = ped.floorsAscended {
                        Divider().frame(height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.f("dashboard.steps.floors_value", floors))
                                .font(.title3.bold().monospacedDigit())
                            Text(L10n.t("dashboard.steps.floors_label"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
            } else {
                Text(L10n.t("dashboard.steps.empty_hint"))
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
                    Text(L10n.f("settings.health.last_sync", timeText))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if store.isMotionPermissionDenied {
                Button {
                    openSystemAppSettings()
                } label: {
                    Label(L10n.t("settings.health.open_motion_settings"), systemImage: "gearshape.fill")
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
        case "healthkit": return L10n.t("dashboard.sleep.source_healthkit")
        case "shortcuts": return L10n.t("dashboard.sleep.source_shortcuts")
        default: return L10n.t("dashboard.sleep.source_manual")
        }
    }

    private func activitySourceBadge(_ source: String) -> String {
        switch source {
        case "coremotion": return L10n.t("dashboard.activity.source_coremotion")
        case "shortcuts": return L10n.t("dashboard.activity.source_shortcuts")
        case "healthkit": return L10n.t("dashboard.activity.source_healthkit")
        default: return source
        }
    }

    private var externalActivitiesBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L10n.t("dashboard.activity.title"), systemImage: "figure.run")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(store.todayExternalActivities) { act in
                HStack(spacing: 6) {
                    Text(LocalizedActivityType.displayName(act.activityType))
                        .font(.subheadline.weight(.medium))
                    Text(activitySourceBadge(act.source))
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.subtleFill)
                        .foregroundStyle(.secondary)
                        .clipShape(Capsule())
                    Spacer()
                    Text(L10n.f("common.minutes_short", max(1, act.durationSec / 60)))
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
            Text(L10n.t("dashboard.activity.footnote"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .pulseCard()
    }
}
