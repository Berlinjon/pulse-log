import SwiftUI
import CoreDomain

public struct OnboardingTargetsSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var sex: BiologicalSex = .male
    @State private var birthYear: Int = 1996
    @State private var heightCm: Double = 175
    @State private var weightKg: Double = 72
    @State private var initialWeightKg: Double?
    @State private var activity: ActivityLevel = .moderate
    @State private var goal: GoalType = .maintain
    @State private var isConnectingHealth = false

    public init(store: AppStore) {
        self.store = store
    }

    private var previewTargets: NutritionTargets {
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: Date())
        let age = max(14, min(100, currentYear - birthYear))
        return NutritionCalculator.recommendedTargets(
            sex: sex,
            age: age,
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

                    Stepper("出生年份：\(birthYear)", value: $birthYear, in: 1940...2012)
                    HStack {
                        Text("身高 (cm)")
                        Spacer()
                        TextField("175", value: $heightCm, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    HStack {
                        Text("当前体重 (kg)")
                        Spacer()
                        TextField("72", value: $weightKg, format: .number)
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

                Section("Apple Health（可选）") {
                    Button {
                        isConnectingHealth = true
                        Task {
                            await store.connectAndSyncHealthKit()
                            isConnectingHealth = false
                        }
                    } label: {
                        HStack {
                            Label("连接 Apple Health 自动同步体重与睡眠", systemImage: "heart.fill")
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
