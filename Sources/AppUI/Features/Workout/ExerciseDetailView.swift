import SwiftUI
import CoreDomain

public struct ExerciseDetailView: View {
    @Bindable public var store: AppStore
    public let exercise: Exercise
    @Environment(\.dismiss) private var dismiss

    public init(store: AppStore, exercise: Exercise) {
        self.store = store
        self.exercise = exercise
    }

    private var personalRecord: ExercisePR? {
        let allRecent = (try? store.workoutRepo.fetchCompletedSets(sinceMs: 0)) ?? []
        let matching = allRecent.filter { $0.0.exerciseId == exercise.id }.map(\.0)
        return WorkoutMetricsCalculator.personalRecord(for: exercise, completedSets: matching)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let map = store.muscleMap {
                        VStack(spacing: 8) {
                            MuscleMapView(
                                geometry: map,
                                mode: .highlight(
                                    primary: Set(exercise.primaryMuscles),
                                    secondary: Set(exercise.secondaryMuscles)
                                ),
                                showBothSides: true
                            )
                            .frame(height: 220)

                            HStack(spacing: 16) {
                                legendDot(color: AppTheme.coralAccent, text: "主练：\(exercise.primaryMuscles.map(\.zhName).joined(separator: "、"))")
                                if !exercise.secondaryMuscles.isEmpty {
                                    legendDot(color: AppTheme.coralSoft, text: "协同：\(exercise.secondaryMuscles.map(\.zhName).joined(separator: "、"))")
                                }
                            }
                            .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .pulseCard()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(exercise.nameZh)
                            .font(.title3.bold())
                        Text(exercise.nameEn)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            tagBadge(exercise.trackingType.zhLabel)
                            tagBadge("MET \(String(format: "%.1f", exercise.met))")
                            tagBadge(exercise.difficulty)
                        }

                        if !exercise.descriptionZh.isEmpty {
                            Divider()
                            Text("动作说明")
                                .font(.headline)
                            Text(exercise.descriptionZh)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .pulseCard()

                    if let pr = personalRecord {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("个人最佳记录 (PR)", systemImage: "trophy.fill")
                                .font(.headline)
                                .foregroundStyle(AppTheme.nutritionAmber)
                            Text(pr.zhSummary)
                                .font(.title3.bold().monospacedDigit())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .pulseCard()
                    }
                }
                .padding(16)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle("动作详情")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).foregroundStyle(.secondary)
        }
    }

    private func tagBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(AppTheme.subtleFill)
            .clipShape(Capsule())
    }
}

extension ExerciseTrackingType {
    public var zhLabel: String {
        switch self {
        case .weightedReps: return "负重次数"
        case .bodyweightReps: return "自重次数"
        case .duration: return "静态计时"
        case .cardio: return "有氧耐力"
        }
    }
}

extension ExercisePR {
    public var zhSummary: String {
        switch self {
        case let .weighted(e1rm, weight, reps):
            return String(format: "估算 1RM %.1f kg（%.1f kg × %d 次）", e1rm, weight, reps)
        case let .bodyweight(added, reps):
            return added > 0 ? String(format: "+%.1f kg × %d 次", added, reps) : "自重最高 \(reps) 次"
        case let .duration(sec):
            return "最长坚持 \(sec) 秒"
        case let .cardio(dist, dur):
            return dist > 0 ? String(format: "最远 %.0f 米 · 最长 %d 分钟", dist, dur / 60) : "最长 \(dur / 60) 分钟"
        }
    }
}
