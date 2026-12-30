import Foundation

/// User-facing statistics timezone preference for daily health and training buckets.
public enum StatsTimeZoneOption: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case followSystem = "follow_system"
    case chinaStandard = "china_standard"

    public var id: String { rawValue }

    public var zhDisplayName: String {
        switch self {
        case .followSystem:
            return "跟随系统"
        case .chinaStandard:
            return "中国标准时间（UTC+8）"
        }
    }
}

/// Resolves the statistics timezone and provides Gregorian calendar helpers.
/// All APIs are `Sendable` and safe to call from concurrent health-sync work.
public enum StatsTimeZone: Sendable {
    public static let chinaStandardIdentifier = "Asia/Shanghai"
    public static let userDefaultsKey = "pulselog.statsTimeZone"

    /// China Standard Time (`Asia/Shanghai`, UTC+8, no DST).
    public static var chinaStandard: TimeZone {
        TimeZone(identifier: chinaStandardIdentifier) ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt
    }

    public static func resolvedTimeZone(
        option: StatsTimeZoneOption = StatsTimeZoneStore.standard.load()
    ) -> TimeZone {
        switch option {
        case .followSystem:
            return .current
        case .chinaStandard:
            return chinaStandard
        }
    }

    public static func calendar(timeZone: TimeZone = resolvedTimeZone()) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    public static func startOfDay(
        for date: Date,
        timeZone: TimeZone = resolvedTimeZone()
    ) -> Date {
        calendar(timeZone: timeZone).startOfDay(for: date)
    }

    public static func date(
        byAdding component: Calendar.Component,
        value: Int,
        to date: Date,
        timeZone: TimeZone = resolvedTimeZone()
    ) -> Date? {
        calendar(timeZone: timeZone).date(byAdding: component, value: value, to: date)
    }

    /// Inclusive start-of-day through `now` in the statistics timezone, plus the matching `dateKey`.
    public static func todayQueryWindow(
        now: Date = Date(),
        timeZone: TimeZone = resolvedTimeZone()
    ) -> (start: Date, end: Date, dateKey: String) {
        let start = startOfDay(for: now, timeZone: timeZone)
        return (start, now, DateKey.from(now, timeZone: timeZone))
    }
}

/// Thread-safe `UserDefaults` persistence for the statistics timezone option.
public final class StatsTimeZoneStore: @unchecked Sendable {
    public static let standard = StatsTimeZoneStore(defaults: .standard)

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func load() -> StatsTimeZoneOption {
        lock.lock()
        defer { lock.unlock() }
        guard let raw = defaults.string(forKey: StatsTimeZone.userDefaultsKey),
              let option = StatsTimeZoneOption(rawValue: raw) else {
            return .followSystem
        }
        return option
    }

    public func save(_ option: StatsTimeZoneOption) {
        lock.lock()
        defaults.set(option.rawValue, forKey: StatsTimeZone.userDefaultsKey)
        lock.unlock()
    }
}
