import Foundation
import CoreDomain
import LocalDatabase

public enum ShortcutsSyncError: Error, Equatable, Sendable {
    case unsupportedURL
    case invalidPayload
    case emptyPayload
}

public struct ShortcutsSyncBatch: Sendable, Equatable {
    public let sleepLogs: [SleepLog]
    public let bodyMetrics: [BodyMetric]
    public let externalActivities: [ExternalActivity]

    public var totalItemCount: Int {
        sleepLogs.count + bodyMetrics.count + externalActivities.count
    }

    public init(
        sleepLogs: [SleepLog] = [],
        bodyMetrics: [BodyMetric] = [],
        externalActivities: [ExternalActivity] = []
    ) {
        self.sleepLogs = sleepLogs
        self.bodyMetrics = bodyMetrics
        self.externalActivities = externalActivities
    }
}

public struct ShortcutsSyncResult: Sendable, Equatable {
    public let sleepCount: Int
    public let bodyMetricCount: Int
    public let workoutCount: Int

    public var totalImported: Int {
        sleepCount + bodyMetricCount + workoutCount
    }

    public var zhSummary: String {
        localizedSummary(for: .zhHans)
    }

    public func localizedSummary(for language: AppLanguage = .current) -> String {
        var parts: [String] = []
        if sleepCount > 0 {
            parts.append(localizedFormat("shortcuts.summary.sleep", bundle: .module, language: language, sleepCount))
        }
        if workoutCount > 0 {
            parts.append(localizedFormat("shortcuts.summary.workout", bundle: .module, language: language, workoutCount))
        }
        if bodyMetricCount > 0 {
            parts.append(localizedFormat("shortcuts.summary.metric", bundle: .module, language: language, bodyMetricCount))
        }
        if parts.isEmpty {
            return localizedString("shortcuts.summary.empty", bundle: .module, language: language)
        }
        let sep = localizedString("shortcuts.summary.separator", bundle: .module, language: language)
        return localizedFormat("shortcuts.summary.prefix", bundle: .module, language: language, parts.joined(separator: sep))
    }
}

/// Parses `pulselog://sync?...` URLs and raw JSON payloads produced by iOS Shortcuts,
/// allowing free Personal Team accounts to import Apple Health sleep, swimming, running, and weight.
public enum ShortcutsSyncParser {
    private struct JSONPayload: Decodable {
        struct SleepPayload: Decodable {
            let date: String?
            let totalMinutes: Int?
            let totalHours: Double?
            let deepMinutes: Int?
            let remMinutes: Int?
            let coreMinutes: Int?
            let startAt: String?
            let endAt: String?
        }

        struct WorkoutPayload: Decodable {
            let date: String?
            let type: String
            let durationSec: Int?
            let durationMin: Double?
            let distanceM: Double?
            let distanceKm: Double?
            let activeKcal: Double?
            let startedAt: String?
        }

        let date: String?
        let sleep: SleepPayload?
        let sleepMinutes: Int?
        let sleepHours: Double?
        let weightKg: Double?
        let bodyFatPercent: Double?
        let workouts: [WorkoutPayload]?
    }

    public static func parse(
        url: URL,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> ShortcutsSyncBatch {
        guard let scheme = url.scheme?.lowercased(), scheme == "pulselog" else {
            throw ShortcutsSyncError.unsupportedURL
        }
        let host = (url.host ?? "").lowercased()
        guard host == "sync" || url.path.lowercased().contains("sync") else {
            throw ShortcutsSyncError.unsupportedURL
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        var queryMap: [String: String] = [:]
        for item in items {
            if let value = item.value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                queryMap[item.name.lowercased()] = value
            }
        }

        if let rawPayload = queryMap["payload"] {
            return try parseJSONStringOrBase64(rawPayload, now: now, timeZone: timeZone)
        }

        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        let dateKey = validatedDateKey(queryMap["date"]) ?? DateKey.from(now, timeZone: timeZone)
        var sleepLogs: [SleepLog] = []
        var metrics: [BodyMetric] = []
        var activities: [ExternalActivity] = []

        // 1. Sleep
        let sleepMin: Int? = {
            if let m = queryMap["sleep_min"].flatMap(Double.init), m > 0 {
                return Int(m.rounded())
            }
            if let h = queryMap["sleep_hours"].flatMap(Double.init), h > 0 {
                return Int((h * 60.0).rounded())
            }
            return nil
        }()
        if let totalMin = sleepMin {
            let deep = queryMap["deep_min"].flatMap(Double.init).map { Int($0.rounded()) }
            let rem = queryMap["rem_min"].flatMap(Double.init).map { Int($0.rounded()) }
            let core = queryMap["core_min"].flatMap(Double.init).map { Int($0.rounded()) }
            let endMs = nowMs
            let startMs = endMs - Int64(totalMin) * 60_000
            sleepLogs.append(SleepLog(
                id: UUID().uuidString,
                dateKey: dateKey,
                startAt: startMs,
                endAt: endMs,
                totalMinutes: totalMin,
                deepMinutes: deep,
                remMinutes: rem,
                coreMinutes: core,
                source: "shortcuts",
                externalId: "shortcuts-sleep-\(dateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }

        // 2. Weight & Body Fat
        if let weight = queryMap["weight_kg"].flatMap(Double.init), weight > 0, weight < 400 {
            metrics.append(BodyMetric(
                id: UUID().uuidString,
                dateKey: dateKey,
                metricType: .weightKg,
                value: weight,
                unit: "kg",
                source: "shortcuts",
                externalId: "shortcuts-weight-\(dateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }
        if let bf = queryMap["body_fat"].flatMap(Double.init), bf > 0, bf < 80 {
            metrics.append(BodyMetric(
                id: UUID().uuidString,
                dateKey: dateKey,
                metricType: .bodyFatPercent,
                value: bf,
                unit: "%",
                source: "shortcuts",
                externalId: "shortcuts-bodyfat-\(dateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }

        // 3. Single workout via query params
        if let rawType = queryMap["workout"] {
            let durationSec: Int = {
                if let sec = queryMap["duration_sec"].flatMap(Double.init), sec > 0 {
                    return Int(sec.rounded())
                }
                if let min = queryMap["duration_min"].flatMap(Double.init), min > 0 {
                    return Int((min * 60.0).rounded())
                }
                return 0
            }()
            if durationSec > 0 {
                let normalizedType = normalizeWorkoutType(rawType)
                let distM: Double? = {
                    if let m = queryMap["distance_m"].flatMap(Double.init), m > 0 { return m }
                    if let km = queryMap["distance_km"].flatMap(Double.init), km > 0 { return km * 1000.0 }
                    return nil
                }()
                let kcal = queryMap["kcal"].flatMap(Double.init).flatMap { $0 > 0 ? Int($0.rounded()) : nil }
                let startedDate = queryMap["started_at"].flatMap(parseISO8601Date) ?? now.addingTimeInterval(-Double(durationSec))
                let startedMs = Int64((startedDate.timeIntervalSince1970 * 1000.0).rounded())
                let extId = "shortcuts-workout-\(dateKey)-\(normalizedType)-\(durationSec)-\(Int((distM ?? 0).rounded()))"
                activities.append(ExternalActivity(
                    id: UUID().uuidString,
                    dateKey: dateKey,
                    activityType: normalizedType,
                    durationSec: durationSec,
                    activeKcal: kcal,
                    distanceM: distM,
                    source: "shortcuts",
                    externalId: extId,
                    startedAt: startedMs,
                    createdAt: nowMs,
                    updatedAt: nowMs
                ))
            }
        }

        let batch = ShortcutsSyncBatch(sleepLogs: sleepLogs, bodyMetrics: metrics, externalActivities: activities)
        guard batch.totalItemCount > 0 else {
            throw ShortcutsSyncError.emptyPayload
        }
        return batch
    }

    /// Accepts either a `pulselog://sync?...` string or raw JSON directly (useful for clipboard paste in Settings).
    public static func parseText(
        _ input: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> ShortcutsSyncBatch {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ShortcutsSyncError.emptyPayload }
        if trimmed.lowercased().hasPrefix("pulselog://"), let url = URL(string: trimmed) {
            return try parse(url: url, now: now, timeZone: timeZone)
        }
        return try parseJSONStringOrBase64(trimmed, now: now, timeZone: timeZone)
    }

    public static func parseJSONStringOrBase64(
        _ raw: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) throws -> ShortcutsSyncBatch {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let data: Data
        if trimmed.hasPrefix("{") {
            guard let utf8 = trimmed.data(using: .utf8) else { throw ShortcutsSyncError.invalidPayload }
            data = utf8
        } else if let decoded = Data(base64Encoded: trimmed) {
            data = decoded
        } else {
            throw ShortcutsSyncError.invalidPayload
        }

        let payload: JSONPayload
        do {
            payload = try JSONDecoder().decode(JSONPayload.self, from: data)
        } catch {
            throw ShortcutsSyncError.invalidPayload
        }

        let nowMs = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
        let defaultDateKey = validatedDateKey(payload.date) ?? DateKey.from(now, timeZone: timeZone)
        var sleepLogs: [SleepLog] = []
        var metrics: [BodyMetric] = []
        var activities: [ExternalActivity] = []

        if let s = payload.sleep {
            let totalMin = s.totalMinutes ?? s.totalHours.map { Int(($0 * 60.0).rounded()) } ?? 0
            if totalMin > 0 {
                let dKey = validatedDateKey(s.date) ?? defaultDateKey
                let endDate = s.endAt.flatMap(parseISO8601Date) ?? now
                let startDate = s.startAt.flatMap(parseISO8601Date) ?? endDate.addingTimeInterval(-Double(totalMin) * 60.0)
                sleepLogs.append(SleepLog(
                    id: UUID().uuidString,
                    dateKey: dKey,
                    startAt: Int64((startDate.timeIntervalSince1970 * 1000.0).rounded()),
                    endAt: Int64((endDate.timeIntervalSince1970 * 1000.0).rounded()),
                    totalMinutes: totalMin,
                    deepMinutes: s.deepMinutes,
                    remMinutes: s.remMinutes,
                    coreMinutes: s.coreMinutes,
                    source: "shortcuts",
                    externalId: "shortcuts-sleep-\(dKey)",
                    createdAt: nowMs,
                    updatedAt: nowMs
                ))
            }
        } else if let topSleepMin = payload.sleepMinutes ?? payload.sleepHours.map({ Int(($0 * 60.0).rounded()) }), topSleepMin > 0 {
            let endMs = nowMs
            let startMs = endMs - Int64(topSleepMin) * 60_000
            sleepLogs.append(SleepLog(
                id: UUID().uuidString,
                dateKey: defaultDateKey,
                startAt: startMs,
                endAt: endMs,
                totalMinutes: topSleepMin,
                source: "shortcuts",
                externalId: "shortcuts-sleep-\(defaultDateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }

        if let weight = payload.weightKg, weight > 0, weight < 400 {
            metrics.append(BodyMetric(
                id: UUID().uuidString,
                dateKey: defaultDateKey,
                metricType: .weightKg,
                value: weight,
                unit: "kg",
                source: "shortcuts",
                externalId: "shortcuts-weight-\(defaultDateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }
        if let bf = payload.bodyFatPercent, bf > 0, bf < 80 {
            metrics.append(BodyMetric(
                id: UUID().uuidString,
                dateKey: defaultDateKey,
                metricType: .bodyFatPercent,
                value: bf,
                unit: "%",
                source: "shortcuts",
                externalId: "shortcuts-bodyfat-\(defaultDateKey)",
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }

        for w in payload.workouts ?? [] {
            let durationSec = w.durationSec ?? w.durationMin.map { Int(($0 * 60.0).rounded()) } ?? 0
            guard durationSec > 0 else { continue }
            let dKey = validatedDateKey(w.date) ?? defaultDateKey
            let normalizedType = normalizeWorkoutType(w.type)
            let distM = w.distanceM ?? w.distanceKm.map { $0 * 1000.0 }
            let kcal = w.activeKcal.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
            let startedDate = w.startedAt.flatMap(parseISO8601Date) ?? now.addingTimeInterval(-Double(durationSec))
            let startedMs = Int64((startedDate.timeIntervalSince1970 * 1000.0).rounded())
            let anchorKey = w.startedAt ?? "\(durationSec)-\(Int((distM ?? 0).rounded()))"
            let extId = "shortcuts-workout-\(dKey)-\(normalizedType)-\(anchorKey)"
            activities.append(ExternalActivity(
                id: UUID().uuidString,
                dateKey: dKey,
                activityType: normalizedType,
                durationSec: durationSec,
                activeKcal: kcal,
                distanceM: distM.flatMap { $0 > 0 ? $0 : nil },
                source: "shortcuts",
                externalId: extId,
                startedAt: startedMs,
                createdAt: nowMs,
                updatedAt: nowMs
            ))
        }

        let batch = ShortcutsSyncBatch(sleepLogs: sleepLogs, bodyMetrics: metrics, externalActivities: activities)
        guard batch.totalItemCount > 0 else {
            throw ShortcutsSyncError.emptyPayload
        }
        return batch
    }

    @discardableResult
    public static func apply(
        _ batch: ShortcutsSyncBatch,
        to repo: HealthMetricsRepository
    ) throws -> ShortcutsSyncResult {
        for log in batch.sleepLogs {
            try repo.upsertSleepLog(log)
        }
        for metric in batch.bodyMetrics {
            try repo.upsertExternalBodyMetric(metric)
        }
        for act in batch.externalActivities {
            try repo.upsertExternalActivity(act)
        }
        return ShortcutsSyncResult(
            sleepCount: batch.sleepLogs.count,
            bodyMetricCount: batch.bodyMetrics.count,
            workoutCount: batch.externalActivities.count
        )
    }

    public static func normalizeWorkoutType(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = cleaned.lowercased()
        if lower.contains("swim") || cleaned.contains("泳") { return "游泳" }
        if lower.contains("run") || lower.contains("jog") || cleaned.contains("跑") { return "慢跑" }
        if lower.contains("cycl") || lower.contains("bike") || cleaned.contains("骑") { return "骑行" }
        if lower.contains("walk") || cleaned.contains("步行") || cleaned.contains("健走") { return "步行" }
        if lower.contains("yoga") || cleaned.contains("瑜伽") { return "瑜伽" }
        if lower.contains("hik") || cleaned.contains("徒步") || cleaned.contains("登山") { return "徒步" }
        if lower.contains("hiit") || lower.contains("interval") { return "HIIT" }
        if lower.contains("strength") || cleaned.contains("力量") { return "力量训练" }
        if lower.contains("badminton") || cleaned.contains("羽毛球") { return "羽毛球" }
        if lower.contains("basketball") || cleaned.contains("篮球") { return "篮球" }
        return cleaned.isEmpty ? "运动" : cleaned
    }

    private static func validatedDateKey(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.count == 10,
              raw[raw.index(raw.startIndex, offsetBy: 4)] == "-",
              raw[raw.index(raw.startIndex, offsetBy: 7)] == "-" else {
            return nil
        }
        return raw
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = formatter.date(from: raw) { return d }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }
}
