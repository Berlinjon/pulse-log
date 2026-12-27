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
                Section(L10n.t("quick_weight.weight_section")) {
                    TextField(L10n.t("quick_weight.weight_placeholder"), text: $weightText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
                Section(L10n.t("quick_weight.height_section")) {
                    TextField(L10n.t("quick_weight.height_placeholder"), text: $heightText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            }
            .navigationTitle(L10n.t("quick_weight.title"))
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
                    Button(L10n.t("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.save")) {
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
                Section(L10n.t("quick_sleep.section")) {
                    Stepper(L10n.f("quick_sleep.hours", hours), value: $hours, in: 0...16)
                    Stepper(L10n.f("quick_sleep.minutes", minutes), value: $minutes, in: 0...55, step: 5)
                }
            }
            .navigationTitle(L10n.t("quick_sleep.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.save")) {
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
