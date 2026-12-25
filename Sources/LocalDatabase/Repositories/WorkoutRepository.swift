import Foundation
import CoreDomain

public struct WorkoutRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    public func saveTemplate(_ template: WorkoutTemplate, items: [WorkoutTemplateItem]) throws {
        guard items.allSatisfy({ $0.templateId == template.id }) else {
            throw SQLiteError.constraintViolation(
                message: "All WorkoutTemplateItem.templateId values must match template.id ('\(template.id)')."
            )
        }

        try db.write { conn in
            let templateSync = template.syncStatus.rawValue
            try conn.execute(
                """
                INSERT INTO workout_templates (
                    id, name, notes, is_starter, created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, NULL, ?)
                ON CONFLICT(id) DO UPDATE SET
                    name = excluded.name,
                    notes = excluded.notes,
                    is_starter = excluded.is_starter,
                    updated_at = excluded.updated_at,
                    deleted_at = NULL,
                    sync_status = excluded.sync_status;
                """,
                arguments: [
                    .text(template.id),
                    .text(template.name),
                    .optionalText(template.notes),
                    .bool(template.isStarter),
                    .int64(template.createdAt),
                    .int64(template.updatedAt),
                    .text(templateSync),
                ]
            )

            // Soft-delete previous items not in the updated set
            try conn.execute(
                """
                UPDATE workout_template_items
                SET deleted_at = ?, updated_at = ?, sync_status = ?
                WHERE template_id = ? AND deleted_at IS NULL;
                """,
                arguments: [
                    .int64(template.updatedAt),
                    .int64(template.updatedAt),
                    .text(templateSync),
                    .text(template.id),
                ]
            )

            for item in items {
                if let existing = try conn.queryOne(
                    "SELECT template_id FROM workout_template_items WHERE id = ? LIMIT 1;",
                    arguments: [.text(item.id)]
                ), existing.string("template_id") != template.id {
                    throw SQLiteError.constraintViolation(
                        message: "WorkoutTemplateItem '\(item.id)' belongs to another template."
                    )
                }

                try conn.execute(
                    """
                    INSERT INTO workout_template_items (
                        id, template_id, exercise_id, order_index, default_sets, default_reps, default_rest_sec,
                        created_at, updated_at, deleted_at, sync_status
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        exercise_id = excluded.exercise_id,
                        order_index = excluded.order_index,
                        default_sets = excluded.default_sets,
                        default_reps = excluded.default_reps,
                        default_rest_sec = excluded.default_rest_sec,
                        updated_at = excluded.updated_at,
                        deleted_at = NULL,
                        sync_status = excluded.sync_status;
                    """,
                    arguments: [
                        .text(item.id),
                        .text(item.templateId),
                        .text(item.exerciseId),
                        .int(item.orderIndex),
                        .int(item.defaultSets),
                        .optionalInt(item.defaultReps),
                        .optionalInt(item.defaultRestSec),
                        .int64(item.createdAt),
                        .int64(item.updatedAt),
                        .text(item.syncStatus.rawValue),
                    ]
                )
            }
        }
    }

    public func fetchTemplates() throws -> [(WorkoutTemplate, [WorkoutTemplateItem])] {
        try db.read { conn in
            let templateRows = try conn.query(
                "SELECT * FROM workout_templates WHERE deleted_at IS NULL ORDER BY is_starter ASC, updated_at DESC;"
            )
            var result: [(WorkoutTemplate, [WorkoutTemplateItem])] = []
            for row in templateRows {
                let template = try WorkoutTemplate.from(row: row)
                let itemRows = try conn.query(
                    """
                    SELECT * FROM workout_template_items
                    WHERE template_id = ? AND deleted_at IS NULL
                    ORDER BY order_index ASC;
                    """,
                    arguments: [.text(template.id)]
                )
                let items = try itemRows.map { try WorkoutTemplateItem.from(row: $0) }
                result.append((template, items))
            }
            return result
        }
    }

    public func startSession(title: String, templateId: String?, startedAt: Int64) throws -> WorkoutSession {
        let session = WorkoutSession(
            id: UUID().uuidString,
            templateId: templateId,
            title: title,
            startedAt: startedAt,
            endedAt: nil,
            totalVolumeKg: 0,
            estimatedKcal: nil,
            notes: nil,
            externalId: nil,
            createdAt: startedAt,
            updatedAt: startedAt,
            deletedAt: nil,
            syncStatus: .pending
        )
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO workout_sessions (
                    id, template_id, title, started_at, ended_at, total_volume_kg, estimated_kcal,
                    notes, external_id, created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, NULL, 0, NULL, NULL, NULL, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(session.id),
                    .optionalText(session.templateId),
                    .text(session.title),
                    .int64(session.startedAt),
                    .int64(session.createdAt),
                    .int64(session.updatedAt),
                ]
            )
        }
        return session
    }

    @discardableResult
    public func addOrUpdateSet(_ set: WorkoutSet) throws -> WorkoutSet {
        var updated = set
        updated.syncStatus = .pending
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO workout_sets (
                    id, session_id, exercise_id, order_index, set_number, set_type,
                    weight_kg, reps, duration_sec, distance_m, rpe, is_completed,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending')
                ON CONFLICT(id) DO UPDATE SET
                    order_index = excluded.order_index,
                    set_number = excluded.set_number,
                    set_type = excluded.set_type,
                    weight_kg = excluded.weight_kg,
                    reps = excluded.reps,
                    duration_sec = excluded.duration_sec,
                    distance_m = excluded.distance_m,
                    rpe = excluded.rpe,
                    is_completed = excluded.is_completed,
                    updated_at = excluded.updated_at,
                    deleted_at = NULL,
                    sync_status = 'pending';
                """,
                arguments: [
                    .text(updated.id),
                    .text(updated.sessionId),
                    .text(updated.exerciseId),
                    .int(updated.orderIndex),
                    .int(updated.setNumber),
                    .text(updated.setType.rawValue),
                    .optionalDouble(updated.weightKg),
                    .optionalInt(updated.reps),
                    .optionalInt(updated.durationSec),
                    .optionalDouble(updated.distanceM),
                    .optionalDouble(updated.rpe),
                    .bool(updated.isCompleted),
                    .int64(updated.createdAt),
                    .int64(updated.updatedAt),
                ]
            )
            try Self.recomputeSessionVolume(sessionId: updated.sessionId, at: updated.updatedAt, conn: conn)
        }
        return updated
    }

    public func softDeleteSet(id: String, at timestampMs: Int64) throws {
        try db.write { conn in
            guard let row = try conn.queryOne(
                "SELECT session_id FROM workout_sets WHERE id = ? LIMIT 1;",
                arguments: [.text(id)]
            ), let sessionId = row.string("session_id") else {
                return
            }

            try conn.execute(
                """
                UPDATE workout_sets
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ?;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(id)]
            )
            try Self.recomputeSessionVolume(sessionId: sessionId, at: timestampMs, conn: conn)
        }
    }

    public func completeSession(id: String, endedAt: Int64, notes: String?) throws -> WorkoutSession {
        try db.write { conn in
            let volume = try Self.recomputeSessionVolume(sessionId: id, at: endedAt, conn: conn)
            try conn.execute(
                """
                UPDATE workout_sessions
                SET ended_at = ?, total_volume_kg = ?, notes = COALESCE(?, notes),
                    updated_at = ?, sync_status = 'pending'
                WHERE id = ?;
                """,
                arguments: [
                    .int64(endedAt),
                    .double(volume),
                    .optionalText(notes),
                    .int64(endedAt),
                    .text(id),
                ]
            )
            guard let row = try conn.queryOne(
                "SELECT * FROM workout_sessions WHERE id = ? LIMIT 1;",
                arguments: [.text(id)]
            ) else {
                throw SQLiteError.invalidRow(column: "id")
            }
            return try WorkoutSession.from(row: row)
        }
    }

    public func updateSessionExternalId(id: String, externalId: String) throws {
        try db.write { conn in
            try conn.execute(
                "UPDATE workout_sessions SET external_id = ? WHERE id = ?;",
                arguments: [.text(externalId), .text(id)]
            )
        }
    }

    /// Returns completed non-warmup sets from the most recent prior completed session for prefill reference.
    public func fetchLastPerformedSets(
        forExerciseId exerciseId: String,
        excludingSessionId: String?
    ) throws -> [WorkoutSet] {
        try db.read { conn in
            var sql = """
            SELECT ws.session_id
            FROM workout_sets ws
            JOIN workout_sessions s ON s.id = ws.session_id
            WHERE ws.exercise_id = ?
              AND ws.deleted_at IS NULL
              AND ws.is_completed = 1
              AND ws.set_type != 'warmup'
              AND s.deleted_at IS NULL
              AND s.ended_at IS NOT NULL
            """
            var args: [SQLiteValue] = [.text(exerciseId)]
            if let excludingSessionId {
                sql += " AND s.id != ?"
                args.append(.text(excludingSessionId))
            }
            sql += " ORDER BY s.started_at DESC LIMIT 1;"

            guard let latestRow = try conn.queryOne(sql, arguments: args),
                  let lastSessionId = latestRow.string("session_id") else {
                return []
            }

            let rows = try conn.query(
                """
                SELECT * FROM workout_sets
                WHERE session_id = ?
                  AND exercise_id = ?
                  AND deleted_at IS NULL
                  AND is_completed = 1
                  AND set_type != 'warmup'
                ORDER BY order_index ASC, set_number ASC;
                """,
                arguments: [.text(lastSessionId), .text(exerciseId)]
            )
            return try rows.map { try WorkoutSet.from(row: $0) }
        }
    }

    public func fetchCompletedSets(sinceMs: Int64) throws -> [(WorkoutSet, Exercise)] {
        try db.read { conn in
            let rows = try conn.query(
                """
                SELECT ws.id AS ws_id, ws.session_id AS ws_session_id, ws.exercise_id AS ws_exercise_id,
                       ws.order_index AS ws_order_index, ws.set_number AS ws_set_number, ws.set_type AS ws_set_type,
                       ws.weight_kg AS ws_weight_kg, ws.reps AS ws_reps, ws.duration_sec AS ws_duration_sec,
                       ws.distance_m AS ws_distance_m, ws.rpe AS ws_rpe, ws.is_completed AS ws_is_completed,
                       ws.created_at AS ws_created_at, ws.updated_at AS ws_updated_at,
                       ws.deleted_at AS ws_deleted_at, ws.sync_status AS ws_sync_status,
                       e.*
                FROM workout_sets ws
                JOIN workout_sessions s ON s.id = ws.session_id
                JOIN exercises e ON e.id = ws.exercise_id
                WHERE ws.deleted_at IS NULL
                  AND ws.is_completed = 1
                  AND s.deleted_at IS NULL
                  AND s.started_at >= ?
                ORDER BY s.started_at ASC, ws.order_index ASC, ws.set_number ASC;
                """,
                arguments: [.int64(sinceMs)]
            )
            return try rows.map { row in
                let exercise = try Exercise.from(row: row)
                let set = WorkoutSet(
                    id: try row.requiredString("ws_id"),
                    sessionId: try row.requiredString("ws_session_id"),
                    exerciseId: try row.requiredString("ws_exercise_id"),
                    orderIndex: try row.requiredInt("ws_order_index"),
                    setNumber: try row.requiredInt("ws_set_number"),
                    setType: SetType(rawValue: row.string("ws_set_type") ?? "") ?? .working,
                    weightKg: row.double("ws_weight_kg"),
                    reps: row.int("ws_reps"),
                    durationSec: row.int("ws_duration_sec"),
                    distanceM: row.double("ws_distance_m"),
                    rpe: row.double("ws_rpe"),
                    isCompleted: row.bool("ws_is_completed"),
                    createdAt: try row.requiredInt64("ws_created_at"),
                    updatedAt: try row.requiredInt64("ws_updated_at"),
                    deletedAt: row.int64("ws_deleted_at"),
                    syncStatus: SyncStatus(rawValue: row.string("ws_sync_status") ?? "") ?? .pending
                )
                return (set, exercise)
            }
        }
    }

    public func fetchSessions(fromMs: Int64, toMs: Int64) throws -> [WorkoutSession] {
        try db.read { conn in
            let rows = try conn.query(
                """
                SELECT * FROM workout_sessions
                WHERE deleted_at IS NULL AND started_at >= ? AND started_at <= ?
                ORDER BY started_at DESC;
                """,
                arguments: [.int64(fromMs), .int64(toMs)]
            )
            return try rows.map { try WorkoutSession.from(row: $0) }
        }
    }

    public func fetchActiveSession() throws -> WorkoutSession? {
        try db.read { conn in
            guard let row = try conn.queryOne(
                """
                SELECT * FROM workout_sessions
                WHERE deleted_at IS NULL AND ended_at IS NULL
                ORDER BY started_at DESC
                LIMIT 1;
                """
            ) else {
                return nil
            }
            return try WorkoutSession.from(row: row)
        }
    }

    public func fetchCompletedSessions(limit: Int = 30) throws -> [WorkoutSession] {
        try db.read { conn in
            let rows = try conn.query(
                """
                SELECT * FROM workout_sessions
                WHERE deleted_at IS NULL AND ended_at IS NOT NULL
                ORDER BY started_at DESC
                LIMIT ?;
                """,
                arguments: [.int(limit)]
            )
            return try rows.map { try WorkoutSession.from(row: $0) }
        }
    }

    public func fetchSessionSets(sessionId: String) throws -> [WorkoutSet] {
        try db.read { conn in
            let rows = try conn.query(
                """
                SELECT * FROM workout_sets
                WHERE session_id = ? AND deleted_at IS NULL
                ORDER BY order_index ASC, set_number ASC, created_at ASC;
                """,
                arguments: [.text(sessionId)]
            )
            return try rows.map { try WorkoutSet.from(row: $0) }
        }
    }

    public func softDeleteIncompleteSets(sessionId: String, at timestampMs: Int64) throws {
        try db.write { conn in
            try conn.execute(
                """
                UPDATE workout_sets
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE session_id = ? AND deleted_at IS NULL AND is_completed = 0;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(sessionId)]
            )
        }
    }

    public func discardSession(id: String, at timestampMs: Int64) throws {
        try db.write { conn in
            try conn.execute(
                """
                UPDATE workout_sets
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE session_id = ? AND deleted_at IS NULL;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(id)]
            )
            try conn.execute(
                """
                UPDATE workout_sessions
                SET deleted_at = ?, updated_at = ?, sync_status = 'pending'
                WHERE id = ? AND deleted_at IS NULL;
                """,
                arguments: [.int64(timestampMs), .int64(timestampMs), .text(id)]
            )
        }
    }

    public func reopenSession(id: String, at timestampMs: Int64) throws -> WorkoutSession {
        try db.write { conn in
            try conn.execute(
                """
                UPDATE workout_sessions
                SET ended_at = NULL, updated_at = ?, sync_status = 'pending'
                WHERE id = ? AND deleted_at IS NULL;
                """,
                arguments: [.int64(timestampMs), .text(id)]
            )
            guard let row = try conn.queryOne(
                "SELECT * FROM workout_sessions WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
                arguments: [.text(id)]
            ) else {
                throw SQLiteError.invalidRow(column: "id")
            }
            return try WorkoutSession.from(row: row)
        }
    }

    @discardableResult
    private static func recomputeSessionVolume(
        sessionId: String,
        at timestampMs: Int64,
        conn: SQLiteConnection
    ) throws -> Double {
        let rows = try conn.query(
            "SELECT * FROM workout_sets WHERE session_id = ? AND deleted_at IS NULL;",
            arguments: [.text(sessionId)]
        )
        let sets = try rows.map { try WorkoutSet.from(row: $0) }
        let volume = WorkoutMetricsCalculator.sessionVolumeKg(sets: sets)
        try conn.execute(
            """
            UPDATE workout_sessions
            SET total_volume_kg = ?, updated_at = ?, sync_status = 'pending'
            WHERE id = ?;
            """,
            arguments: [.double(volume), .int64(timestampMs), .text(sessionId)]
        )
        return volume
    }
}
