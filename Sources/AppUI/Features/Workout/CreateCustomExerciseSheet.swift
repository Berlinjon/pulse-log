import SwiftUI
import CoreDomain

public struct CreateCustomExerciseSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var nameZh: String = ""
    @State private var primaryMuscle: MuscleGroup = .chest
    @State private var equipment: String = "Dumbbell"
    @State private var trackingType: ExerciseTrackingType = .weightedReps
    @State private var descriptionZh: String = ""

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("custom_exercise.section")) {
                    TextField(L10n.t("custom_exercise.name_placeholder"), text: $nameZh)
                    Picker(L10n.t("custom_exercise.primary_muscle"), selection: $primaryMuscle) {
                        ForEach(MuscleGroup.allCases, id: \.self) { m in
                            Text(m.localizedName()).tag(m)
                        }
                    }
                    Picker(L10n.t("custom_exercise.tracking_type"), selection: $trackingType) {
                        ForEach(ExerciseTrackingType.allCases, id: \.self) { t in
                            Text(t.localizedLabel).tag(t)
                        }
                    }
                    TextField(L10n.t("custom_exercise.equipment_placeholder"), text: $equipment)
                    TextField(L10n.t("custom_exercise.notes_placeholder"), text: $descriptionZh)
                }
            }
            .navigationTitle(L10n.t("custom_exercise.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.save")) {
                        let trimmed = nameZh.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        let nowMs = DateKey.nowUnixMs()
                        let ex = Exercise(
                            id: UUID().uuidString,
                            slug: "custom-\(UUID().uuidString.prefix(8))",
                            nameZh: trimmed,
                            nameEn: trimmed,
                            aliases: [],
                            descriptionZh: descriptionZh,
                            primaryMuscles: [primaryMuscle],
                            secondaryMuscles: [],
                            equipment: [equipment.isEmpty ? "Bodyweight" : equipment],
                            movementPatterns: [],
                            difficulty: "intermediate",
                            trackingType: trackingType,
                            met: 5.0,
                            isCustom: true,
                            createdAt: nowMs,
                            updatedAt: nowMs,
                            syncStatus: .pending
                        )
                        _ = try? store.exerciseRepo.createCustomExercise(ex)
                        try? store.reloadAll()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
