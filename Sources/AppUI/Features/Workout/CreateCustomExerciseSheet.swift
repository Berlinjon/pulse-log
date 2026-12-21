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
                Section("自定义动作") {
                    TextField("动作名称（如 泽奇深蹲）", text: $nameZh)
                    Picker("主练肌群", selection: $primaryMuscle) {
                        ForEach(MuscleGroup.allCases, id: \.self) { m in
                            Text(m.zhName).tag(m)
                        }
                    }
                    Picker("记录方式", selection: $trackingType) {
                        ForEach(ExerciseTrackingType.allCases, id: \.self) { t in
                            Text(t.zhLabel).tag(t)
                        }
                    }
                    TextField("器械（如 Barbell / Bodyweight）", text: $equipment)
                    TextField("动作要点（可选）", text: $descriptionZh)
                }
            }
            .navigationTitle("新建动作")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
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
