import SwiftUI

public struct QuickWeightSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var weightText: String = ""
    @State private var heightText: String = ""

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("记录今日体重 (kg)") {
                    TextField("例如 72.5", text: $weightText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                Section("身高 (cm，用于计算 BMI)") {
                    TextField("例如 175", text: $heightText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            }
            .navigationTitle("记录体重")
            .onAppear {
                if let latest = store.latestWeightKg {
                    weightText = String(format: "%.1f", latest)
                }
                if let height = store.userProfile.heightCm {
                    heightText = String(format: "%.0f", height)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let parsedHeight = Double(heightText.trimmingCharacters(in: .whitespaces))
                        if let h = parsedHeight, h > 0, h != store.userProfile.heightCm {
                            var updated = store.userProfile
                            updated.heightCm = h
                            try? store.updateProfile(updated)
                        }
                        if let val = Double(weightText.trimmingCharacters(in: .whitespaces)), val > 0 {
                            try? store.logManualWeight(val)
                            dismiss()
                        } else if parsedHeight != nil {
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

public struct QuickSleepSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var hours: Int = 7
    @State private var minutes: Int = 30

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("补录昨晚睡眠时长") {
                    Stepper("小时：\(hours) 小时", value: $hours, in: 0...16)
                    Stepper("分钟：\(minutes) 分钟", value: $minutes, in: 0...55, step: 5)
                }
            }
            .navigationTitle("记录睡眠")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let total = hours * 60 + minutes
                        if total > 0 {
                            try? store.logManualSleep(totalMinutes: total)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
