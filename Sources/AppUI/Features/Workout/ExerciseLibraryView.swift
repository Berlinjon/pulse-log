import SwiftUI
import CoreDomain

public struct ExerciseLibraryView: View {
    @Bindable public var store: AppStore
    public var onSelectForActiveSession: ((Exercise) -> Void)?

    @State private var query: String = ""
    @State private var selectedMuscle: MuscleGroup?
    @State private var selectedEquipment: String?
    @State private var showMuscleMapFilter: Bool = true
    @State private var detailExercise: Exercise?
    @State private var showCreateCustom = false

    private var quickEquipments: [(label: String, canonical: String)] {
        [
            (L10n.t("equip.bodyweight"), "Bodyweight"),
            (L10n.t("equip.barbell"), "Barbell"),
            (L10n.t("equip.dumbbell"), "Dumbbell"),
            (L10n.t("equip.cable"), "Cable Machine"),
            (L10n.t("equip.machine"), "Machine"),
            (L10n.t("equip.band"), "Band"),
            (L10n.t("equip.kettlebell"), "Kettlebell"),
        ]
    }

    public init(store: AppStore, onSelectForActiveSession: ((Exercise) -> Void)? = nil) {
        self.store = store
        self.onSelectForActiveSession = onSelectForActiveSession
    }

    private var results: [Exercise] {
        _ = store.catalogRevision
        return (try? store.exerciseRepo.search(
            query: query,
            muscle: selectedMuscle,
            equipment: selectedEquipment,
            difficulty: nil,
            limit: 120
        )) ?? []
    }

    public var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField(L10n.t("library.search_placeholder"), text: $query)
                    .textFieldStyle(.roundedBorder)

                Button {
                    withAnimation { showMuscleMapFilter.toggle() }
                } label: {
                    Image(systemName: showMuscleMapFilter ? "figure.stand" : "figure.stand.line.dotted.figure.stand")
                        .foregroundStyle(showMuscleMapFilter ? AppTheme.coralAccent : .secondary)
                        .padding(8)
                        .background(AppTheme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                if onSelectForActiveSession == nil {
                    Button {
                        showCreateCustom = true
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(AppTheme.coralAccent)
                            .padding(8)
                            .background(AppTheme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            if showMuscleMapFilter, let map = store.muscleMap {
                VStack(spacing: 6) {
                    HStack {
                        Text(selectedMuscle.map { L10n.f("library.filtered_muscle", $0.localizedName()) } ?? L10n.t("library.tap_muscle_hint"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(selectedMuscle == nil ? .secondary : AppTheme.coralAccent)
                        Spacer()
                        if selectedMuscle != nil {
                            Button(L10n.t("common.clear")) { selectedMuscle = nil }
                                .font(.caption)
                        }
                    }
                    MuscleMapView(
                        geometry: map,
                        mode: .filter(selected: selectedMuscle) { tapped in
                            selectedMuscle = (selectedMuscle == tapped) ? nil : tapped
                        },
                        showBothSides: true
                    )
                    .frame(height: 175)
                }
                .pulseCard()
                .padding(.horizontal, 16)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: L10n.t("library.all_equipment"), isSelected: selectedEquipment == nil) {
                        selectedEquipment = nil
                    }
                    ForEach(quickEquipments, id: \.canonical) { item in
                        filterChip(title: item.label, isSelected: selectedEquipment == item.canonical) {
                            selectedEquipment = (selectedEquipment == item.canonical) ? nil : item.canonical
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            List(results) { ex in
                Button {
                    if let onSelect = onSelectForActiveSession {
                        onSelect(ex)
                    } else {
                        detailExercise = ex
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(ex.localizedName())
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                if case .local3DModel = store.mediaProvider.media(for: ex) {
                                    Text("3D")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(AppTheme.coralAccent.opacity(0.14))
                                        .foregroundStyle(AppTheme.coralAccent)
                                        .clipShape(Capsule())
                                }
                                if ex.isCustom {
                                    Text(L10n.t("common.custom"))
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(AppTheme.nutritionGreen.opacity(0.16))
                                        .foregroundStyle(AppTheme.nutritionGreen)
                                        .clipShape(Capsule())
                                }
                            }
                            Text("\(ex.primaryMuscles.map { $0.localizedName() }.joined(separator: "·")) | \(ex.equipment.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: onSelectForActiveSession != nil ? "plus.circle.fill" : "chevron.right")
                            .font(.caption)
                            .foregroundStyle(onSelectForActiveSession != nil ? AppTheme.coralAccent : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .sheet(item: $detailExercise) { ex in
            ExerciseDetailView(store: store, exercise: ex)
        }
        .sheet(isPresented: $showCreateCustom) {
            CreateCustomExerciseSheet(store: store)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? AppTheme.coralAccent : AppTheme.cardBackground)
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
