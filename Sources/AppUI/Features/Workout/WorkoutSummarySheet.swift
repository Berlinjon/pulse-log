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
                        Text("训练完成！")
                            .font(.title2.bold())
                        Text(summary.session.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        statTile(title: "总容量", value: String(format: "%.0f kg", summary.session.totalVolumeKg))
                        statTile(title: "有效组数", value: "\(summary.completedSetCount) 组")
                        statTile(title: "耗时", value: "\(max(1, summary.durationSeconds / 60)) 分钟")
                    }

                    if let map = muscleMap {
                        VStack(spacing: 8) {
                            Text("本次发力肌群")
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
            .navigationTitle("训练总结")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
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
