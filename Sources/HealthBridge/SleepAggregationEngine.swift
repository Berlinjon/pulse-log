import Foundation
import CoreDomain

public enum SleepStage: String, Sendable, Equatable, Codable {
    case asleepCore
    case asleepDeep
    case asleepREM
    case asleepUnspecified
    case awake

    public var isAsleep: Bool {
        self != .awake
    }

    var specificityRank: Int {
        switch self {
        case .asleepDeep, .asleepREM, .asleepCore: return 2
        case .asleepUnspecified: return 1
        case .awake: return 0
        }
    }
}

public enum SleepSourceTier: Int, Comparable, Sendable, Equatable {
    case other = 0
    case iphone = 1
    case thirdPartyWearable = 2
    case appleWatch = 3

    public static func < (lhs: SleepSourceTier, rhs: SleepSourceTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct RawSleepSample: Sendable, Equatable {
    public let start: Date
    public let end: Date
    public let stage: SleepStage
    public let sourceTier: SleepSourceTier
    public let bundleIdentifier: String

    public init(
        start: Date,
        end: Date,
        stage: SleepStage,
        sourceTier: SleepSourceTier,
        bundleIdentifier: String
    ) {
        self.start = start
        self.end = end
        self.stage = stage
        self.sourceTier = sourceTier
        self.bundleIdentifier = bundleIdentifier
    }
}

public enum SleepAggregationEngine {
    /// Classifies HealthKit source priority: Apple Watch > Third-Party Wearable/App > Apple iPhone > Other.
    public static func classifySourceTier(productType: String?, bundleIdentifier: String) -> SleepSourceTier {
        let product = (productType ?? "").lowercased()
        let bundle = bundleIdentifier.lowercased()

        // 1. Apple Watch (native WatchOS Health/Sleep sensors)
        if bundle.hasPrefix("com.apple.") && (product.hasPrefix("watch") || bundle.contains("watch")) {
            return .appleWatch
        }
        // 2. Third-party wearables & sleep apps (even when synced through an iPhone companion app)
        if !bundle.hasPrefix("com.apple.") && !bundle.isEmpty {
            return .thirdPartyWearable
        }
        // 3. Apple iPhone / built-in Health sources (`com.apple.health` or `com.apple.health.<UUID>`)
        if product.hasPrefix("iphone") || bundle.hasPrefix("com.apple.health") {
            return .iphone
        }
        return .other
    }

    /// Aggregates raw HealthKit sleep category samples into one deduplicated `SleepLog` per wake-up night:
    /// - Filters out samples authored by `excludingBundleId` (echo prevention) and invalid `end <= start` intervals.
    /// - Keeps `.awake` samples in the sweep-line so higher-tier confirmed `.awake` (e.g. Apple Watch)
    ///   carves out overlapping lower-tier `.asleepUnspecified` (e.g. iPhone) without inflating total sleep.
    /// - Assigns each sample to its wake-up `dateKey` using the `18:00 (D-1) ..< 18:00 (D)` window.
    public static func aggregate(
        samples: [RawSleepSample],
        excludingBundleId: String? = Bundle.main.bundleIdentifier,
        timeZone: TimeZone = StatsTimeZone.resolvedTimeZone(),
        nowMs: Int64 = DateKey.nowUnixMs()
    ) -> [SleepLog] {
        let filtered = samples.filter { sample in
            guard sample.end > sample.start else { return false }
            if let ownId = excludingBundleId, !ownId.isEmpty, sample.bundleIdentifier == ownId {
                return false
            }
            return true
        }
        guard !filtered.isEmpty else { return [] }

        var buckets: [String: [RawSleepSample]] = [:]
        for sample in filtered {
            // Shifting +6 hours maps [D-1 18:00, D 18:00) cleanly onto calendar day D
            let wakeBucketDate = sample.end.addingTimeInterval(6 * 3600)
            let key = DateKey.from(wakeBucketDate, timeZone: timeZone)
            buckets[key, default: []].append(sample)
        }

        var results: [SleepLog] = []
        for dateKey in buckets.keys.sorted() {
            guard let nightSamples = buckets[dateKey], !nightSamples.isEmpty else { continue }
            if let log = aggregateSingleNight(dateKey: dateKey, samples: nightSamples, nowMs: nowMs) {
                results.append(log)
            }
        }
        return results
    }

    private static func aggregateSingleNight(
        dateKey: String,
        samples: [RawSleepSample],
        nowMs: Int64
    ) -> SleepLog? {
        var boundariesSet = Set<TimeInterval>()
        boundariesSet.reserveCapacity(samples.count * 2)
        for s in samples {
            boundariesSet.insert(s.start.timeIntervalSince1970)
            boundariesSet.insert(s.end.timeIntervalSince1970)
        }
        let boundaries = boundariesSet.sorted()
        guard boundaries.count >= 2 else { return nil }

        var totalSec: TimeInterval = 0
        var deepSec: TimeInterval = 0
        var remSec: TimeInterval = 0
        var coreSec: TimeInterval = 0
        var earliestStart: TimeInterval?
        var latestEnd: TimeInterval?

        for i in 0..<(boundaries.count - 1) {
            let segStart = boundaries[i]
            let segEnd = boundaries[i + 1]
            let duration = segEnd - segStart
            guard duration > 0 else { continue }

            let midpoint = segStart + duration / 2.0
            var winner: RawSleepSample?
            for sample in samples {
                let sStart = sample.start.timeIntervalSince1970
                let sEnd = sample.end.timeIntervalSince1970
                if sStart <= midpoint && midpoint < sEnd {
                    if let current = winner {
                        // Higher source tier always wins (Watch .awake beats iPhone .asleepUnspecified).
                        // Within the same tier, asleep stages take precedence over .awake.
                        if sample.sourceTier > current.sourceTier ||
                            (sample.sourceTier == current.sourceTier && sample.stage.specificityRank > current.stage.specificityRank) {
                            winner = sample
                        }
                    } else {
                        winner = sample
                    }
                }
            }

            guard let chosen = winner, chosen.stage.isAsleep else { continue }
            totalSec += duration
            if earliestStart == nil || segStart < earliestStart! { earliestStart = segStart }
            if latestEnd == nil || segEnd > latestEnd! { latestEnd = segEnd }

            switch chosen.stage {
            case .asleepDeep: deepSec += duration
            case .asleepREM: remSec += duration
            case .asleepCore: coreSec += duration
            case .asleepUnspecified, .awake: break
            }
        }

        let totalMin = Int((totalSec / 60.0).rounded())
        guard totalMin > 0, let startTs = earliestStart, let endTs = latestEnd else { return nil }

        let deepMin = deepSec > 0 ? Int((deepSec / 60.0).rounded()) : nil
        let remMin = remSec > 0 ? Int((remSec / 60.0).rounded()) : nil
        let coreMin = coreSec > 0 ? Int((coreSec / 60.0).rounded()) : nil

        return SleepLog(
            id: UUID().uuidString,
            dateKey: dateKey,
            startAt: Int64((startTs * 1000.0).rounded()),
            endAt: Int64((endTs * 1000.0).rounded()),
            totalMinutes: totalMin,
            deepMinutes: deepMin,
            remMinutes: remMin,
            coreMinutes: coreMin,
            source: "healthkit",
            externalId: "sleep-\(dateKey)",
            createdAt: nowMs,
            updatedAt: nowMs,
            deletedAt: nil,
            syncStatus: .pending
        )
    }
}
