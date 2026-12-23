import Foundation
import CoreDomain

/// Default Release-safe media provider: uses MIT anatomical vector muscle map + CC BY 4.0 Chinese descriptions.
/// Never resolves watermarked `previews.movekit.com` URLs.
public struct VectorAnatomyMediaProvider: ExerciseMediaProvider, Sendable {
    public init() {}

    public func media(for exercise: Exercise) -> ExerciseMediaAsset {
        .vectorAnatomyOnly
    }
}

/// Public-domain (Unlicense) two-frame human demonstration photo provider backed by `yuhonas/free-exercise-db`
/// via jsDelivr CDN, with automatic fallback to `.vectorAnatomyOnly` for unmapped or custom exercises.
public struct FreeExerciseDBMediaProvider: ExerciseMediaProvider, Sendable {
    private static let cdnBaseURL = "https://cdn.jsdelivr.net/gh/yuhonas/free-exercise-db@main/exercises/"
    private let slugToImages: [String: [String]]

    public init(bundle: Bundle? = nil) {
        let resolvedBundle = bundle ?? .module
        if let url = resolvedBundle.url(forResource: "free_exercise_db_map", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) {
            self.slugToImages = decoded
        } else {
            self.slugToImages = [:]
        }
    }

    public var mappedExerciseCount: Int {
        slugToImages.count
    }

    public func media(for exercise: Exercise) -> ExerciseMediaAsset {
        guard !exercise.isCustom,
              let paths = slugToImages[exercise.slug],
              !paths.isEmpty else {
            return .vectorAnatomyOnly
        }
        let urls = paths.compactMap { path -> URL? in
            let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
            return URL(string: Self.cdnBaseURL + encoded)
        }
        return urls.isEmpty ? .vectorAnatomyOnly : .remoteImageSequence(urls: urls)
    }
}

/// Optional drop-in provider for commercially licensed MoveKit offline H.264 MP4 packs.
/// Falls back cleanly to `.vectorAnatomyOnly` when an exercise video is not bundled locally.
public struct BundledPackMediaProvider: ExerciseMediaProvider, Sendable {
    private let packDirectoryURL: URL

    public init(packDirectoryURL: URL) {
        self.packDirectoryURL = packDirectoryURL
    }

    public func media(for exercise: Exercise) -> ExerciseMediaAsset {
        let videoURL = packDirectoryURL.appendingPathComponent("\(exercise.slug).mp4")
        guard FileManager.default.fileExists(atPath: videoURL.path) else {
            return .vectorAnatomyOnly
        }
        let posterURL = packDirectoryURL.appendingPathComponent("\(exercise.slug).webp")
        let resolvedPoster = FileManager.default.fileExists(atPath: posterURL.path) ? posterURL : nil
        return .localVideo(url: videoURL, posterURL: resolvedPoster)
    }
}

#if DEBUG
/// Development-only preview provider physically excluded from Release builds.
public struct DebugPreviewMediaProvider: ExerciseMediaProvider, Sendable {
    public init() {}

    public func media(for exercise: Exercise) -> ExerciseMediaAsset {
        guard !exercise.isCustom,
              let videoURL = URL(string: "https://previews.movekit.com/exercises/\(exercise.slug)/video.mp4") else {
            return .vectorAnatomyOnly
        }
        let posterURL = URL(string: "https://previews.movekit.com/exercises/\(exercise.slug)/poster-thumb.webp")
        return .debugRemotePreview(url: videoURL, posterURL: posterURL)
    }
}
#endif
