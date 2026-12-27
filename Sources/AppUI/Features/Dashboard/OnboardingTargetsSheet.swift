import SwiftUI
import CoreDomain

public struct OnboardingTargetsSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sex: BiologicalSex = .male
    @State private var birthYear: Int = 1996
    @State private var birthMonth: Int = 6
    @State private var isBirthPickerExpanded: Bool = false
    @State private var heightCm: Double = 175
    @State private var weightKg: Double = 72
    @State private var initialWeightKg: Double?
    @State private var activity: ActivityLevel = .moderate
    @State private var goal: GoalType = .maintain
    @State private var isConnectingHealth = false

    private var decadePresets: [(label: String, year: Int, range: ClosedRange<Int>)] {
        [
            (L10n.t("onboarding.decade.70s"), 1975, 1970...1979),
            (L10n.t("onboarding.decade.80s"), 1985, 1980...1989),
            (L10n.t("onboarding.decade.90s"), 1995, 1990...1999),
            (L10n.t("onboarding.decade.00s"), 2005, 2000...2009),
        ]
    }

    public init(store: AppStore) {
        self.store = store
    }

    private var exactAge: Int {
        BodyMetricsCalculator.exactAge(birthYear: birthYear, birthMonth: birthMonth)
    }

    private var previewTargets: NutritionTargets {
        let clampedAge = max(14, min(100, exactAge))
        return NutritionCalculator.recommendedTargets(
            sex: sex,
            age: clampedAge,
            heightCm: heightCm,
            weightKg: weightKg,
            activity: activity,
            goal: goal
        )
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("onboarding.vitals.section")) {
                    Picker(L10n.t("onboarding.vitals.sex"), selection: $sex) {
                        Text(L10n.t("settings.3d.male")).tag(BiologicalSex.male)
                        Text(L10n.t("settings.3d.female")).tag(BiologicalSex.female)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            isBirthPickerExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text(L10n.t("onboarding.vitals.birth_ym"))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(L10n.f("onboarding.vitals.birth_ym_format", birthYear, birthMonth))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text(L10n.f("onboarding.vitals.age_badge", exactAge))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(AppTheme.coralAccent.opacity(0.14))
                                .foregroundStyle(AppTheme.coralAccent)
                                .clipShape(Capsule())
                            Image(systemName: isBirthPickerExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    if isBirthPickerExpanded {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                ForEach(decadePresets, id: \.year) { preset in
                                    let isSelected = preset.range.contains(birthYear)
                                    Button {
                                        withAnimation(.easeOut(duration: 0.18)) {
                                            birthYear = preset.year
                                        }
                                        Haptics.light()
                                    } label: {
                                        Text(preset.label)
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 6)
                                            .background(isSelected ? AppTheme.coralAccent : AppTheme.subtleFill)
                                            .foregroundStyle(isSelected ? .white : .primary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack(spacing: 0) {
                                Picker(L10n.t("onboarding.vitals.birth_year"), selection: $birthYear) {
                                    ForEach(1940...2015, id: \.self) { year in
                                        Text(L10n.f("onboarding.vitals.year_item", year)).tag(year)
                                    }
                                }
                                #if os(iOS)
                                .pickerStyle(.wheel)
                                #endif
                                .frame(maxWidth: .infinity)

                                Picker(L10n.t("onboarding.vitals.birth_month"), selection: $birthMonth) {
                                    ForEach(1...12, id: \.self) { month in
                                        Text(L10n.f("onboarding.vitals.month_item", month)).tag(month)
                                    }
                                }
                                #if os(iOS)
                                .pickerStyle(.wheel)
                                #endif
                                .frame(maxWidth: .infinity)
                            }
                            .frame(height: 140)
                            .clipped()

                            Text(L10n.f("onboarding.vitals.age_note", exactAge))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }

                    HStack {
                        Text(L10n.t("onboarding.vitals.height"))
                        Spacer()
                        TextField("175", value: $heightCm, format: .number)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text(L10n.t("onboarding.vitals.weight"))
                        Spacer()
                        TextField("72", value: $weightKg, format: .number)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                }

                Section(L10n.t("onboarding.activity.section")) {
                    Picker(L10n.t("onboarding.activity.level"), selection: $activity) {
                        Text(L10n.t("onboarding.activity.sedentary")).tag(ActivityLevel.sedentary)
                        Text(L10n.t("onboarding.activity.light")).tag(ActivityLevel.light)
                        Text(L10n.t("onboarding.activity.moderate")).tag(ActivityLevel.moderate)
                        Text(L10n.t("onboarding.activity.active")).tag(ActivityLevel.active)
                        Text(L10n.t("onboarding.activity.very_active")).tag(ActivityLevel.veryActive)
                    }

                    Picker(L10n.t("onboarding.goal.label"), selection: $goal) {
                        Text(L10n.t("onboarding.goal.cut")).tag(GoalType.cut)
                        Text(L10n.t("onboarding.goal.maintain")).tag(GoalType.maintain)
                        Text(L10n.t("onboarding.goal.bulk")).tag(GoalType.bulk)
                    }
                }

                Section(L10n.t("onboarding.preview.section")) {
                    HStack {
                        Text(L10n.t("onboarding.preview.daily_kcal"))
                        Spacer()
                        Text("\(previewTargets.dailyKcal) kcal")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                    Text(L10n.f("onboarding.preview.macros", previewTargets.proteinG, previewTargets.carbsG, previewTargets.fatG))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L10n.t("onboarding.health.section")) {
                    Button {
                        isConnectingHealth = true
                        Task {
                            await store.connectAndSyncHealthKit()
                            isConnectingHealth = false
                        }
                    } label: {
                        HStack {
                            Label(L10n.t("onboarding.health.sync_button"), systemImage: "heart.fill")
                                .foregroundStyle(AppTheme.coralAccent)
                            Spacer()
                            if isConnectingHealth {
                                ProgressView()
                            }
                        }
                    }
                    Text(store.healthSyncStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L10n.t("onboarding.title"))
            .onAppear {
                let profile = store.userProfile
                if let savedSex = profile.biologicalSex { sex = savedSex }
                if let savedBirthYear = profile.birthYear { birthYear = savedBirthYear }
                if let savedBirthMonth = profile.birthMonth, (1...12).contains(savedBirthMonth) {
                    birthMonth = savedBirthMonth
                }
                if let savedHeight = profile.heightCm { heightCm = savedHeight }
                if let savedActivity = profile.activityLevel { activity = savedActivity }
                if let savedGoal = profile.goalType { goal = savedGoal }
                if let latestWeight = store.latestWeightKg {
                    weightKg = latestWeight
                    initialWeightKg = latestWeight
                } else {
                    initialWeightKg = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.later")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("onboarding.save_targets")) {
                        let shouldLogWeight = store.latestWeightKg == nil
                            || abs(weightKg - (initialWeightKg ?? -1)) > 0.01
                        try? store.saveOnboardingTargets(
                            sex: sex,
                            birthYear: birthYear,
                            birthMonth: birthMonth,
                            heightCm: heightCm,
                            currentWeightKg: weightKg,
                            activity: activity,
                            goal: goal,
                            logWeight: shouldLogWeight
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
