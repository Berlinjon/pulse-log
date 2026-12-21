import SwiftUI
import CoreDomain

public struct TemplateEditorSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var notes: String = ""
    @State private var searchQuery: String = ""
    @State private var selectedExercises: [Exercise] = []

    public init(store: AppStore) {
        self.store = store
    }

    private var candidates: [Exercise] {
        _ = store.catalogRevision
        return (try? store.exerciseRepo.search(query: searchQuery, muscle: nil, equipment: nil, difficulty: nil, limit: 40)) ?? []
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("计划信息") {
                    TextField("计划名称（如 胸背超级组）", text: $name)
                    TextField("备注（可选）", text: $notes)
                }

                Section("已选动作（\(selectedExercises.count)）") {
                    if selectedExercises.isEmpty {
                        Text("从下方动作库点选加入计划")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(selectedExercises) { ex in
                            HStack {
                                Text(ex.nameZh)
                                Spacer()
                                Button {
                                    selectedExercises.removeAll { $0.id == ex.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Section("添加动作") {
                    TextField("搜索动作（中英文/别名）", text: $searchQuery)
                    ForEach(candidates) { ex in
                        Button {
                            if !selectedExercises.contains(where: { $0.id == ex.id }) {
                                selectedExercises.append(ex)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ex.nameZh)
                                        .foregroundStyle(.primary)
                                    Text(ex.primaryMuscles.map(\.zhName).joined(separator: " · "))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selectedExercises.contains(where: { $0.id == ex.id }) ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(AppTheme.coralAccent)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("新建训练计划")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !selectedExercises.isEmpty else { return }
                        let nowMs = DateKey.nowUnixMs()
                        let tplId = UUID().uuidString
                        let tpl = WorkoutTemplate(
                            id: tplId,
                            name: trimmed,
                            notes: notes.isEmpty ? nil : notes,
                            isStarter: false,
                            createdAt: nowMs,
                            updatedAt: nowMs,
                            syncStatus: .pending
                        )
                        let items = selectedExercises.enumerated().map { idx, ex in
                            WorkoutTemplateItem(
                                id: UUID().uuidString,
                                templateId: tplId,
                                exerciseId: ex.id,
                                orderIndex: idx,
                                defaultSets: 3,
                                defaultReps: ex.trackingType == .duration ? nil : 10,
                                defaultRestSec: store.userProfile.defaultRestSec,
                                createdAt: nowMs,
                                updatedAt: nowMs,
                                syncStatus: .pending
                            )
                        }
                        try? store.workoutRepo.saveTemplate(tpl, items: items)
                        try? store.reloadAll()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
