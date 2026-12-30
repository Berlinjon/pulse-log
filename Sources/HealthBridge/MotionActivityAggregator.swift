import Foundation
import CoreDomain

public enum MotionActivityKind: String, Sendable, Equatable {
    case walking
    case running
    case cycling
    case stationary
    case automotive
    case unknown

    public var isTrackableWorkout: Bool {
        switch self {
        case .walking, .running, .cycling:
            return true
        case .stationary, .automotive, .unknown:
            return false
        }
    }

    public var zhDisplayName: String {
        switch self {
        case .walking: return "步行"
        case .running: return "慢跑"
        case .cycling: return "骑行"
        case .stationary: return "静止"
        case .automotive: return "乘车"
        case .unknown: return "运动"
        }
    }
}

public enum MotionActivityConfidenceLevel: Int, Sendable, Equatable, Comparable {
    case low = 0
    case medium = 1
    case high = 2

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct RawMotionActivityEvent: Sendable, Equatable {
    public let startDate: Date
    public let kind: MotionActivityKind
    public let confidence: MotionActivityConfidenceLevel

    public init(startDate: Date, kind: MotionActivityKind, confidence: MotionActivityConfidenceLevel) {
        self.startDate = startDate
        self.kind = kind
        self.confidence = confidence
    }
}

public struct MotionActivitySegment: Sendable, Equatable {
    public let kind: MotionActivityKind
    public let startDate: Date
    public let endDate: Date

    public var durationSec: Int {
        max(0, Int(endDate.timeIntervalSince(startDate).rounded()))
    }

    public init(kind: MotionActivityKind, startDate: Date, endDate: Date) {
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate
    }
}

/// Pure Swift CoreMotion event segmenter (testable without iOS hardware).
/// Converts raw `CMMotionActivity` transition events into clean walking/running/cycling segments.
public enum MotionActivityAggregator {
    /// Minimum segment duration to surface as a meaningful exercise session (default 3 minutes).
    public static let defaultMinimumDurationSec = 180
    /// Maximum pause between two segments of the same activity kind to merge into one session (default 90 seconds).
    public static let defaultMergeGapSec: TimeInterval = 90

    public static func extractSegments(
        from events: [RawMotionActivityEvent],
        windowEnd: Date,
        minimumDurationSec: Int = defaultMinimumDurationSec,
        mergeGapSec: TimeInterval = defaultMergeGapSec
    ) -> [MotionActivitySegment] {
        let sorted = events
            .filter { $0.startDate < windowEnd }
            .sorted { $0.startDate < $1.startDate }
        guard !sorted.isEmpty else { return [] }

        var rawSegments: [MotionActivitySegment] = []
        for idx in sorted.indices {
            let current = sorted[idx]
            let nextStart = (idx + 1 < sorted.count) ? sorted[idx + 1].startDate : windowEnd
            // Cap a trailing open event without a following transition to avoid inflating an entire night.
            let cappedEnd = (idx + 1 < sorted.count)
                ? min(nextStart, windowEnd)
                : min(windowEnd, current.startDate.addingTimeInterval(30 * 60))

            guard cappedEnd > current.startDate,
                  current.kind.isTrackableWorkout,
                  current.confidence >= .medium else {
                continue
            }

            if let last = rawSegments.last,
               last.kind == current.kind,
               current.startDate.timeIntervalSince(last.endDate) <= mergeGapSec {
                rawSegments[rawSegments.count - 1] = MotionActivitySegment(
                    kind: last.kind,
                    startDate: last.startDate,
                    endDate: max(last.endDate, cappedEnd)
                )
            } else {
                rawSegments.append(MotionActivitySegment(
                    kind: current.kind,
                    startDate: current.startDate,
                    endDate: cappedEnd
                ))
            }
        }

        return rawSegments.filter { $0.durationSec >= minimumDurationSec }
    }

    public static func makeExternalActivity(
        from segment: MotionActivitySegment,
        distanceM: Double? = nil,
        timeZone: TimeZone = StatsTimeZone.resolvedTimeZone(),
        nowMs: Int64 = DateKey.nowUnixMs()
    ) -> ExternalActivity {
        let startSec = Int64(segment.startDate.timeIntervalSince1970.rounded())
        let startedMs = startSec * 1000
        let dateKey = DateKey.from(segment.startDate, timeZone: timeZone)
        let externalId = "cm-\(segment.kind.rawValue)-\(startSec)"
        return ExternalActivity(
            id: UUID().uuidString,
            dateKey: dateKey,
            activityType: segment.kind.zhDisplayName,
            durationSec: segment.durationSec,
            activeKcal: nil,
            distanceM: distanceM.flatMap { $0 > 0 ? $0 : nil },
            source: "coremotion",
            externalId: externalId,
            startedAt: startedMs,
            createdAt: startedMs,
            updatedAt: nowMs,
            deletedAt: nil,
            syncStatus: .pending
        )
    }
}
