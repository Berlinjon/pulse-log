import SwiftUI
import CoreDomain
import MoveKitCatalog

public struct WorkoutSummarySheet: View {
    public let summary: CompletedWorkoutSummary
    public let muscleMap: MuscleMapGeometry?
    @Environment(\.dismiss) private var dismiss

    public init(summary: CompletedWorkoutSummary, muscleMap: MuscleMapGeometry?) {
        self.summary = summary
        self.muscleMap = muscleMap
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .font(.largeTitle)
                            .foregroundStyle(AppTheme.coralAccent)
                        Text(L10n.t("workout.summary.completed_banner"))
                            .font(.title2.bold())
                        Text(summary.session.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        statTile(title: L10n.t("workout.summary.total_volume"), value: String(format: "%.0f kg", summary.session.totalVolumeKg))
                        statTile(title: L10n.t("workout.summary.completed_sets"), value: L10n.f("workout.summary.sets_value", summary.completedSetCount))
                        statTile(title: L10n.t("workout.summary.duration"), value: L10n.f("common.minutes_short", max(1, summary.durationSeconds / 60)))
                    }

                    if let map = muscleMap {
                        VStack(spacing: 8) {
                            Text(L10n.t("workout.summary.muscles_worked"))
                                .font(.headline)
                            MuscleMapView(
                                geometry: map,
                                mode: .highlight(
                                    primary: summary.workedPrimaryMuscles,
                                    secondary: summary.workedSecondaryMuscles
                                ),
                                showBothSides: true
                            )
                            .frame(height: 220)
                        }
                        .pulseCard()
                    }
                }
                .padding(16)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(L10n.t("workout.summary.title"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(AppTheme.coralAccent)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .pulseCard()
    }
}
