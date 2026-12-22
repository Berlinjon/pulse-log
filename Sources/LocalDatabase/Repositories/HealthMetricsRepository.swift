import Foundation
import CoreDomain

public struct HealthMetricsRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    @discardableResult
    public func logManualBodyMetric(_ metric: BodyMetric) throws -> BodyMetric {
        var saved = metric
        saved.syncStatus = .pending
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO body_metrics (
                    id, date_key, metric_type, value, unit, source, external_id,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(saved.id),
                    .text(saved.dateKey),
                    .text(saved.metricType.rawValue),
                    .double(saved.value),
                    .text(saved.unit),
                    .text(saved.source),
                    .optionalText(saved.externalId),
                    .int64(saved.createdAt),
                    .int64(saved.updatedAt),
                ]
            )
        }
        return saved
    }

    public func updateBodyMetricExternalId(id: String, externalId: String) throws {
        try db.write { conn in
            try conn.execute(
                "UPDATE body_metrics SET external_id = ? WHERE id = ?;",
                arguments: [.text(externalId), .text(id)]
            )
        }
    }

    public func upsertExternalBodyMetric(_ metric: BodyMetric) throws {
        guard let externalId = metric.externalId, !externalId.isEmpty else {
            throw SQLiteError.invalidRow(column: "external_id")
        }
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO body_metrics (
                    id, date_key, metric_type, value, unit, source, external_id,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending')
                ON CONFLICT(source, external_id) WHERE external_id IS NOT NULL DO UPDATE SET
                    date_key = excluded.date_key,
                    metric_type = excluded.metric_type,
                    value = excluded.value,
                    unit = excluded.unit,
                    updated_at = excluded.updated_at,
                    deleted_at = NULL,
                    sync_status = 'pending';
                """,
                arguments: [
                    .text(metric.id),
                    .text(metric.dateKey),
                    .text(metric.metricType.rawValue),
                    .double(metric.value),
                    .text(metric.unit),
                    .text(metric.source),
                    .text(externalId),
                    .int64(metric.createdAt),
                    .int64(metric.updatedAt),
                ]
            )
        }
    }

    public func upsertSleepLog(_ log: SleepLog) throws {
        try db.write { conn in
            if let externalId = log.externalId, !externalId.isEmpty {
                try conn.execute(
                    """
                    INSERT INTO sleep_logs (
                        id, date_key, start_at, end_at, total_minutes, deep_minutes, rem_minutes, core_minutes,
                        source, external_id, created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending')
                    ON CONFLICT(source, external_id) WHERE external_id IS NOT NULL DO UPDATE SET
                        date_key = excluded.date_key,
                        start_at = excluded.start_at,
                        end_at = excluded.end_at,
                        total_minutes = excluded.total_minutes,
                        deep_minutes = excluded.deep_minutes,
                        rem_minutes = excluded.rem_minutes,
                        core_minutes = excluded.core_minutes,
                        updated_at = excluded.updated_at,
                        deleted_at = NULL,
                        sync_status = 'pending';
                    """,
                    arguments: [
                        .text(log.id),
                        .text(log.dateKey),
                        .int64(log.startAt),
                        .int64(log.endAt),
                        .int(log.totalMinutes),
                        .optionalInt(log.deepMinutes),
                        .optionalInt(log.remMinutes),
                        .optionalInt(log.coreMinutes),
                        .text(log.source),
                        .text(externalId),
                        .int64(log.createdAt),
                        .int64(log.updatedAt),
                    ]
                )
            } else {
                try conn.execute(
                    """
                    INSERT INTO sleep_logs (
                        id, date_key, start_at, end_at, total_minutes, deep_minutes, rem_minutes, core_minutes,
                        source, external_id, created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, NULL, 'pending')
                    ON CONFLICT(id) DO UPDATE SET
                        date_key = excluded.date_key,
                        start_at = excluded.start_at,
                        end_at = excluded.end_at,
                        total_minutes = excluded.total_minutes,
                        deep_minutes = excluded.deep_minutes,
                        rem_minutes = excluded.rem_minutes,
                        core_minutes = excluded.core_minutes,
                        updated_at = excluded.updated_at,
                        deleted_at = NULL,
                        sync_status = 'pending';
                    """,
                    arguments: [
                        .text(log.id),
                        .text(log.dateKey),
                        .int64(log.startAt),
                        .int64(log.endAt),
                        .int(log.totalMinutes),
                        .optionalInt(log.deepMinutes),
                        .optionalInt(log.remMinutes),
                        .optionalInt(log.coreMinutes),
                        .text(log.source),
                        .int64(log.createdAt),
                        .int64(log.updatedAt),
                    ]
                )
            }
        }
    }

    public func upsertExternalActivity(_ activity: ExternalActivity) throws {
        try db.write { conn in
            if let externalId = activity.externalId, !externalId.isEmpty {
                try conn.execute(
                    """
                    INSERT INTO external_activities (
                        id, date_key, activity_type, duration_sec, active_kcal, distance_m,
                        source, external_id, started_at, created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending')
                    ON CONFLICT(source, external_id) WHERE external_id IS NOT NULL DO UPDATE SET
                        date_key = excluded.date_key,
                        activity_type = excluded.activity_type,
                        duration_sec = excluded.duration_sec,
                        active_kcal = excluded.active_kcal,
                        distance_m = excluded.distance_m,
                        started_at = excluded.started_at,
                        updated_at = excluded.updated_at,
                        deleted_at = NULL,
                        sync_status = 'pending';
                    """,
                    arguments: [
                        .text(activity.id),
                        .text(activity.dateKey),
                        .text(activity.activityType),
                        .int(activity.durationSec),
                        .optionalInt(activity.activeKcal),
                        .optionalDouble(activity.distanceM),
                        .text(activity.source),
                        .text(externalId),
                        .int64(activity.startedAt),
                        .int64(activity.createdAt),
                        .int64(activity.updatedAt),
                    ]
                )
            } else {
                try conn.execute(
                    """
                    INSERT INTO external_activities (
                        id, date_key, activity_type, duration_sec, active_kcal, distance_m,
                        source, external_id, started_at, created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, NULL, 'pending');
                    """,
                    arguments: [
                        .text(activity.id),
                        .text(activity.dateKey),
                        .text(activity.activityType),
                        .int(activity.durationSec),
                        .optionalInt(activity.activeKcal),
                        .optionalDouble(activity.distanceM),
                        .text(activity.source),
                        .int64(activity.startedAt),
                        .int64(activity.createdAt),
                        .int64(activity.updatedAt),
                    ]
                )
            }
        }
    }

    /// Returns one weight point per date in `[fromDateKey, toDateKey]` (latest sample of that date)
    /// with a true 7-calendar-day trailing moving average (querying 6 days of prior lookback).
    public func fetchWeightTrend(fromDateKey: String, toDateKey: String) throws -> [WeightTrendPoint] {
        let lookbackStartKey = Self.shiftDateKey(fromDateKey, byDays: -6) ?? fromDateKey

        let rows: [BodyMetric] = try db.read { conn in
            try conn.query(
                """
                SELECT * FROM body_metrics
                WHERE metric_type = 'weight_kg'
                  AND deleted_at IS NULL
                  AND date_key >= ?
                  AND date_key <= ?
                ORDER BY date_key ASC, updated_at ASC, created_at ASC;
                """,
                arguments: [.text(lookbackStartKey), .text(toDateKey)]
            ).map { try BodyMetric.from(row: $0) }
        }

        // Collapse multiple entries on the same day to the latest entry for trend display
        var latestByDay: [(dateKey: String, metric: BodyMetric)] = []
        var indexByDay: [String: Int] = [:]
        for metric in rows {
            if let existingIdx = indexByDay[metric.dateKey] {
                latestByDay[existingIdx] = (metric.dateKey, metric)
            } else {
                indexByDay[metric.dateKey] = latestByDay.count
                latestByDay.append((metric.dateKey, metric))
            }
        }

        var points: [WeightTrendPoint] = []
        for i in 0..<latestByDay.count {
            let currentKey = latestByDay[i].dateKey
            guard currentKey >= fromDateKey && currentKey <= toDateKey else { continue }

            let windowStartKey = Self.shiftDateKey(currentKey, byDays: -6) ?? currentKey
            var sum = 0.0
            var count = 0
            for j in stride(from: i, through: 0, by: -1) {
                if latestByDay[j].dateKey < windowStartKey { break }
                sum += latestByDay[j].metric.value
                count += 1
            }
            let avg = count > 0 ? (sum / Double(count)) : latestByDay[i].metric.value
            let item = latestByDay[i].metric
            points.append(WeightTrendPoint(
                dateKey: item.dateKey,
                weightKg: item.value,
                movingAverage7dKg: avg,
                source: item.source
            ))
        }
        return points
    }

    private static func shiftDateKey(_ dateKey: String, byDays delta: Int) -> String? {
        let parts = dateKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .day, value: delta, to: date) else {
            return nil
        }
        return DateKey.from(shifted, timeZone: calendar.timeZone)
    }

    public func fetchSleepLogs(fromDateKey: String, toDateKey: String) throws -> [SleepLog] {
        try db.read { conn in
            try conn.query(
                """
                SELECT * FROM sleep_logs
                WHERE deleted_at IS NULL AND date_key >= ? AND date_key <= ?
                ORDER BY date_key ASC, start_at ASC;
                """,
                arguments: [.text(fromDateKey), .text(toDateKey)]
            ).map { try SleepLog.from(row: $0) }
        }
    }

    public func fetchExternalActivities(dateKey: String) throws -> [ExternalActivity] {
        try db.read { conn in
            try conn.query(
                """
                SELECT * FROM external_activities
                WHERE deleted_at IS NULL AND date_key = ?
                ORDER BY started_at ASC;
                """,
                arguments: [.text(dateKey)]
            ).map { try ExternalActivity.from(row: $0) }
        }
    }
}
