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
                Section(L10n.t("template_editor.info_section")) {
                    TextField(L10n.t("template_editor.name_placeholder"), text: $name)
                    TextField(L10n.t("template_editor.notes_placeholder"), text: $notes)
                }

                Section(L10n.f("template_editor.selected_section", selectedExercises.count)) {
                    if selectedExercises.isEmpty {
                        Text(L10n.t("template_editor.selected_empty"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(selectedExercises) { ex in
                            HStack {
                                Text(ex.localizedName())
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

                Section(L10n.t("template_editor.add_section")) {
                    TextField(L10n.t("template_editor.search_placeholder"), text: $searchQuery)
                    ForEach(candidates) { ex in
                        Button {
                            if !selectedExercises.contains(where: { $0.id == ex.id }) {
                                selectedExercises.append(ex)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ex.localizedName())
                                        .foregroundStyle(.primary)
                                    Text(ex.primaryMuscles.map { $0.localizedName() }.joined(separator: " · "))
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
            .navigationTitle(L10n.t("template_editor.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.save")) {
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
