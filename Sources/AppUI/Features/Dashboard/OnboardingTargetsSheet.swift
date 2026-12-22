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

    private let decadePresets: [(label: String, year: Int, range: ClosedRange<Int>)] = [
        ("70后", 1975, 1970...1979),
        ("80后", 1985, 1980...1989),
        ("90后", 1995, 1990...1999),
        ("00后", 2005, 2000...2009),
    ]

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
                Section("基本体征（用于 Mifflin-St Jeor 算法）") {
                    Picker("生理性别", selection: $sex) {
                        Text("男").tag(BiologicalSex.male)
                        Text("女").tag(BiologicalSex.female)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            isBirthPickerExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text("出生年月")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(String(format: "%d年%02d月", birthYear, birthMonth))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text("\(exactAge) 岁")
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
                                ForEach(decadePresets, id: \.label) { preset in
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
                                Picker("出生年份", selection: $birthYear) {
                                    ForEach(1940...2015, id: \.self) { year in
                                        Text("\(year)年").tag(year)
                                    }
                                }
                                #if os(iOS)
                                .pickerStyle(.wheel)
                                #endif
                                .frame(maxWidth: .infinity)

                                Picker("出生月份", selection: $birthMonth) {
                                    ForEach(1...12, id: \.self) { month in
                                        Text("\(month)月").tag(month)
                                    }
                                }
                                #if os(iOS)
                                .pickerStyle(.wheel)
                                #endif
                                .frame(maxWidth: .infinity)
                            }
                            .frame(height: 140)
                            .clipped()

                            Text("当前实岁：\(exactAge) 周岁 · 已实时参与基础代谢计算")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }

                    HStack {
                        Text("身高 (cm)")
                        Spacer()
                        TextField("175", value: $heightCm, format: .number)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("当前体重 (kg)")
                        Spacer()
                        TextField("72", value: $weightKg, format: .number)
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                }

                Section("活动强度与目标") {
                    Picker("日常活动量", selection: $activity) {
                        Text("久坐少动").tag(ActivityLevel.sedentary)
                        Text("轻度活动").tag(ActivityLevel.light)
                        Text("中度训练（每周3-5练）").tag(ActivityLevel.moderate)
                        Text("高强度训练").tag(ActivityLevel.active)
                        Text("极高强度").tag(ActivityLevel.veryActive)
                    }

                    Picker("阶段目标", selection: $goal) {
                        Text("减脂 (-400 kcal)").tag(GoalType.cut)
                        Text("维持体重").tag(GoalType.maintain)
                        Text("增肌 (+250 kcal)").tag(GoalType.bulk)
                    }
                }

                Section("推荐固定每日目标（实时预览）") {
                    HStack {
                        Text("每日热量目标")
                        Spacer()
                        Text("\(previewTargets.dailyKcal) kcal")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                    Text("蛋白 \(previewTargets.proteinG)g · 碳水 \(previewTargets.carbsG)g · 脂肪 \(previewTargets.fatG)g")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("iPhone 运动与健康同步（可选）") {
                    Button {
                        isConnectingHealth = true
                        Task {
                            await store.connectAndSyncHealthKit()
                            isConnectingHealth = false
                        }
                    } label: {
                        HStack {
                            Label("立即同步 iPhone 运动数据", systemImage: "heart.fill")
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
            .navigationTitle("30 秒定制目标")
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
                    Button("稍后") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存目标") {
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
