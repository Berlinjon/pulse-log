import Foundation
import CoreDomain

public struct WaterRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    @discardableResult
    public func addWater(
        dateKey: String,
        amountMl: Int,
        loggedAt: Int64,
        externalId: String? = nil
    ) throws -> WaterLog {
        let log = WaterLog(
            id: UUID().uuidString,
            dateKey: dateKey,
            amountMl: amountMl,
            loggedAt: loggedAt,
            externalId: externalId,
            createdAt: loggedAt,
            updatedAt: loggedAt,
            deletedAt: nil,
            syncStatus: .pending
        )
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO water_logs (
                    id, date_key, amount_ml, logged_at, external_id,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(log.id),
                    .text(log.dateKey),
                    .int(log.amountMl),
                    .int64(log.loggedAt),
                    .optionalText(log.externalId),
                    .int64(log.createdAt),
                    .int64(log.updatedAt),
                ]
            )
        }
        return log
    }

    @discardableResult
    public func undoLatestWater(dateKey: String, at timestampMs: Int64) throws -> WaterLog? {
        try db.write { conn in
            guard let row = try conn.queryOne(
                """
                SELECT * FROM water_logs
                WHERE date_key = ? AND deleted_at IS NULL
                ORDER BY logged_at DESC, created_at DESC
                LIMIT 1;
                """,
                arguments: [.text(dateKey)]
            ) else {
                return nil
            }
            var latest = try WaterLog.from(row: row)
            try conn.execute(
                """
                UPDATE water_logs
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ?;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(latest.id)]
            )
            latest.deletedAt = timestampMs
            latest.updatedAt = timestampMs
            latest.syncStatus = .pending
            return latest
        }
    }

    @discardableResult
    public func softDeleteWater(id: String, at timestampMs: Int64) throws -> WaterLog? {
        try db.write { conn in
            let existing = try conn.queryOne(
                "SELECT * FROM water_logs WHERE id = ? LIMIT 1;",
                arguments: [.text(id)]
            ).map { try WaterLog.from(row: $0) }
            try conn.execute(
                """
                UPDATE water_logs
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ?;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(id)]
            )
            return existing
        }
    }

    public func updateExternalId(id: String, externalId: String) throws {
        try db.write { conn in
            try conn.execute(
                "UPDATE water_logs SET external_id = ? WHERE id = ?;",
                arguments: [.text(externalId), .text(id)]
            )
        }
    }

    public func fetchWaterLogs(dateKey: String) throws -> [WaterLog] {
        try db.read { conn in
            try conn.query(
                """
                SELECT * FROM water_logs
                WHERE date_key = ? AND deleted_at IS NULL
                ORDER BY logged_at ASC;
                """,
                arguments: [.text(dateKey)]
            ).map { try WaterLog.from(row: $0) }
        }
    }

    public func dailyWaterTotalMl(dateKey: String) throws -> Int {
        try db.read { conn in
            try conn.queryScalarInt(
                """
                SELECT COALESCE(SUM(amount_ml), 0)
                FROM water_logs
                WHERE date_key = ? AND deleted_at IS NULL;
                """,
                arguments: [.text(dateKey)]
            ) ?? 0
        }
    }
}
