import SwiftUI
import CoreDomain
import MoveKitCatalog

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
                            exerciseNameZh: exercise.localizedName()
                        )
                    }
                    #endif

                    if case let .remoteImageSequence(urls) = store.mediaProvider.media(for: exercise),
                       !urls.isEmpty {
                        ExercisePhotoSequenceCard(urls: urls)
                    }

                    if let map = store.muscleMap {
                        let sep = L10n.t("common.list_separator")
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
                                legendDot(
                                    color: AppTheme.coralAccent,
                                    text: L10n.f("exercise.detail.primary_muscles", exercise.primaryMuscles.map { $0.localizedName() }.joined(separator: sep))
                                )
                                if !exercise.secondaryMuscles.isEmpty {
                                    legendDot(
                                        color: AppTheme.coralSoft,
                                        text: L10n.f("exercise.detail.secondary_muscles", exercise.secondaryMuscles.map { $0.localizedName() }.joined(separator: sep))
                                    )
                                }
                            }
                            .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .pulseCard()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(exercise.localizedName())
                            .font(.title3.bold())
                        if AppLanguage.current == .zhHans, !exercise.nameEn.isEmpty, exercise.nameEn != exercise.nameZh {
                            Text(exercise.nameEn)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            tagBadge(exercise.trackingType.localizedLabel)
                            tagBadge("MET \(String(format: "%.1f", exercise.met))")
                            tagBadge(exercise.difficulty)
                        }

                        let descriptionText = LocalizedCatalog.shared.localizedDescription(for: exercise)
                        if !descriptionText.isEmpty {
                            Divider()
                            Text(L10n.t("exercise.detail.instructions"))
                                .font(.headline)
                            Text(descriptionText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .pulseCard()

                    if let pr = personalRecord {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(L10n.t("exercise.detail.pr_title"), systemImage: "trophy.fill")
                                .font(.headline)
                                .foregroundStyle(AppTheme.nutritionAmber)
                            Text(pr.localizedSummary)
                                .font(.title3.bold().monospacedDigit())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .pulseCard()
                    }
                }
                .padding(16)
            }
            .background(AppTheme.pageBackground)
            .navigationTitle(L10n.t("exercise.detail.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("common.close")) { dismiss() }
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
        localizedLabel(for: .zhHans)
    }

    public var localizedLabel: String {
        localizedLabel(for: .current)
    }

    public func localizedLabel(for language: AppLanguage) -> String {
        switch self {
        case .weightedReps: return L10n.t("tracking.weighted_reps", language: language)
        case .bodyweightReps: return L10n.t("tracking.bodyweight_reps", language: language)
        case .duration: return L10n.t("tracking.duration", language: language)
        case .cardio: return L10n.t("tracking.cardio", language: language)
        }
    }
}

extension ExercisePR {
    public var zhSummary: String {
        localizedSummary(for: .zhHans)
    }

    public var localizedSummary: String {
        localizedSummary(for: .current)
    }

    public func localizedSummary(for language: AppLanguage) -> String {
        switch self {
        case let .weighted(e1rm, weight, reps):
            return L10n.f("pr.weighted", language: language, e1rm, weight, reps)
        case let .bodyweight(added, reps):
            return added > 0
                ? L10n.f("pr.bodyweight_added", language: language, added, reps)
                : L10n.f("pr.bodyweight_only", language: language, reps)
        case let .duration(sec):
            return L10n.f("pr.duration", language: language, sec)
        case let .cardio(dist, dur):
            return dist > 0
                ? L10n.f("pr.cardio_dist_dur", language: language, dist, dur / 60)
                : L10n.f("pr.cardio_dur", language: language, dur / 60)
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
                Label(L10n.t("exercise.photo.title"), systemImage: "figure.strengthtraining.traditional")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.coralAccent)
                Spacer()
                if urls.count >= 2 {
                    Button {
                        isPlaying.toggle()
                    } label: {
                        Label(
                            isPlaying ? L10n.t("exercise.photo.pause") : L10n.t("exercise.photo.play"),
                            systemImage: isPlaying ? "pause.circle.fill" : "play.circle.fill"
                        )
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
                                Text(L10n.t("exercise.photo.load_failed"))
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
                        Text(safeIndex == 0 ? L10n.t("exercise.photo.start_pose") : L10n.t("exercise.photo.end_pose"))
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
