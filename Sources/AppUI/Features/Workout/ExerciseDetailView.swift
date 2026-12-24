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
                    #if os(iOS) && canImport(ExercisePlayer)
                    if case let .local3DModel(exercise3DId, dataFolderURL) = store.mediaProvider.media(for: exercise) {
                        Exercise3DPlayerCard(
                            exercise3DId: exercise3DId,
                            dataFolderURL: dataFolderURL,
                            exerciseNameZh: exercise.nameZh
                        )
                    }
                    #endif

                    if case let .remoteImageSequence(urls) = store.mediaProvider.media(for: exercise),
                       !urls.isEmpty {
                        ExercisePhotoSequenceCard(urls: urls)
                    }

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

private struct ExercisePhotoSequenceCard: View {
    let urls: [URL]
    @State private var currentIndex: Int = 0
    @State private var isPlaying: Bool = true

    private var safeIndex: Int {
        guard !urls.isEmpty else { return 0 }
        return currentIndex % urls.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("真人动作示范", systemImage: "figure.strengthtraining.traditional")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                if urls.count >= 2 {
                    Button {
                        isPlaying.toggle()
                    } label: {
                        Label(isPlaying ? "暂停轮播" : "播放轮播", systemImage: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            ZStack(alignment: .bottomTrailing) {
                AsyncImage(url: urls[safeIndex]) { phase in
                    switch phase {
                    case .empty:
                        ZStack {
                            AppTheme.subtleFill
                            ProgressView()
                        }
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        ZStack {
                            AppTheme.subtleFill
                            VStack(spacing: 6) {
                                Image(systemName: "photo")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                Text("示范图加载失败（离线时自动显示下方肌群图）")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                        }
                    @unknown default:
                        AppTheme.subtleFill
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 210)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .animation(.easeInOut(duration: 0.25), value: safeIndex)

                if urls.count >= 2 {
                    Button {
                        isPlaying = false
                        currentIndex = (safeIndex + 1) % urls.count
                    } label: {
                        Text(safeIndex == 0 ? "起始姿势 (1/2) · 点击切换" : "终点姿势 (2/2) · 点击切换")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                }
            }
        }
        .pulseCard()
        .task(id: isPlaying) {
            guard isPlaying, urls.count >= 2 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1300))
                guard !Task.isCancelled, isPlaying else { break }
                currentIndex = (currentIndex + 1) % urls.count
            }
        }
    }
}
