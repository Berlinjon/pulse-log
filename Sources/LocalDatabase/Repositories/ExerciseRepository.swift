import Foundation
import CoreDomain

public struct ExerciseRepository: Sendable {
    private let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    /// Idempotently upserts official catalog exercises (`is_custom = 0`) without touching custom exercises.
    public func upsertCatalogExercises(_ exercises: [Exercise]) throws {
        try db.write { conn in
            let sql = """
            INSERT INTO exercises (
                id, slug, name_zh, name_en, aliases_text, description_zh,
                primary_muscles_json, secondary_muscles_json, equipment_json, movement_pattern_json,
                difficulty, tracking_type, met, is_custom,
                created_at, updated_at, deleted_at, sync_status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, NULL, ?)
            ON CONFLICT(slug) DO UPDATE SET
                name_zh = excluded.name_zh,
                name_en = excluded.name_en,
                aliases_text = excluded.aliases_text,
                description_zh = excluded.description_zh,
                primary_muscles_json = excluded.primary_muscles_json,
                secondary_muscles_json = excluded.secondary_muscles_json,
                equipment_json = excluded.equipment_json,
                movement_pattern_json = excluded.movement_pattern_json,
                difficulty = excluded.difficulty,
                tracking_type = excluded.tracking_type,
                met = excluded.met,
                updated_at = excluded.updated_at,
                deleted_at = NULL
            WHERE exercises.is_custom = 0;
            """
            for ex in exercises {
                try conn.execute(sql, arguments: [
                    .text(ex.id),
                    .text(ex.slug),
                    .text(ex.nameZh),
                    .text(ex.nameEn),
                    .text(ex.aliasesText),
                    .text(ex.descriptionZh),
                    .text(RecordJSONCoding.encodeMuscles(ex.primaryMuscles)),
                    .text(RecordJSONCoding.encodeMuscles(ex.secondaryMuscles)),
                    .text(RecordJSONCoding.encodeStrings(ex.equipment)),
                    .text(RecordJSONCoding.encodeStrings(ex.movementPatterns)),
                    .text(ex.difficulty),
                    .text(ex.trackingType.rawValue),
                    .double(ex.met),
                    .int64(ex.createdAt),
                    .int64(ex.updatedAt),
                    .text(ex.syncStatus.rawValue),
                ])
            }
        }
    }

    @discardableResult
    public func createCustomExercise(_ exercise: Exercise) throws -> Exercise {
        var custom = exercise
        custom.isCustom = true
        custom.syncStatus = .pending
        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO exercises (
                    id, slug, name_zh, name_en, aliases_text, description_zh,
                    primary_muscles_json, secondary_muscles_json, equipment_json, movement_pattern_json,
                    difficulty, tracking_type, met, is_custom,
                    created_at, updated_at, deleted_at, sync_status
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, NULL, 'pending');
                """,
                arguments: [
                    .text(custom.id),
                    .text(custom.slug),
                    .text(custom.nameZh),
                    .text(custom.nameEn),
                    .text(custom.aliasesText),
                    .text(custom.descriptionZh),
                    .text(RecordJSONCoding.encodeMuscles(custom.primaryMuscles)),
                    .text(RecordJSONCoding.encodeMuscles(custom.secondaryMuscles)),
                    .text(RecordJSONCoding.encodeStrings(custom.equipment)),
                    .text(RecordJSONCoding.encodeStrings(custom.movementPatterns)),
                    .text(custom.difficulty),
                    .text(custom.trackingType.rawValue),
                    .double(custom.met),
                    .int64(custom.createdAt),
                    .int64(custom.updatedAt),
                ]
            )
        }
        return custom
    }

    public func fetchBySlug(_ slug: String) throws -> Exercise? {
        try db.read { conn in
            guard let row = try conn.queryOne(
                "SELECT * FROM exercises WHERE slug = ? AND deleted_at IS NULL LIMIT 1;",
                arguments: [.text(slug)]
            ) else { return nil }
            return try Exercise.from(row: row)
        }
    }

    public func fetchById(_ id: String) throws -> Exercise? {
        try db.read { conn in
            guard let row = try conn.queryOne(
                "SELECT * FROM exercises WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
                arguments: [.text(id)]
            ) else { return nil }
            return try Exercise.from(row: row)
        }
    }

    public func countAll() throws -> Int {
        try db.read { conn in
            try conn.queryScalarInt("SELECT COUNT(*) FROM exercises WHERE deleted_at IS NULL;") ?? 0
        }
    }

    /// Safe search across Chinese name, English name, and aliases with facet filtering.
    /// Uses FTS5 for tokenized ASCII/word queries and safe parameterized LIKE fallback for CJK/punctuation queries.
    public func search(
        query: String?,
        muscle: MuscleGroup?,
        equipment: String?,
        difficulty: String?,
        limit: Int? = 100
    ) throws -> [Exercise] {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let candidates: [Exercise] = try db.read { conn in
            var sql = "SELECT e.* FROM exercises e"
            var conditions: [String] = ["e.deleted_at IS NULL"]
            var args: [SQLiteValue] = []

            if !trimmed.isEmpty {
                if Self.shouldUseFTS5(trimmed), let ftsQuery = Self.buildSafeFTS5Query(trimmed) {
                    sql += " JOIN exercises_fts f ON e.rowid = f.rowid"
                    conditions.append("exercises_fts MATCH ?")
                    args.append(.text(ftsQuery))
                } else {
                    let pattern = "%\(Self.escapeLike(trimmed))%"
                    conditions.append("(e.name_zh LIKE ? ESCAPE '\\' OR e.name_en LIKE ? ESCAPE '\\' OR e.aliases_text LIKE ? ESCAPE '\\')")
                    args.append(.text(pattern))
                    args.append(.text(pattern))
                    args.append(.text(pattern))
                }
            }

            if let difficulty, !difficulty.isEmpty {
                conditions.append("e.difficulty = ?")
                args.append(.text(difficulty))
            }

            sql += " WHERE " + conditions.joined(separator: " AND ")
            sql += " ORDER BY e.is_custom DESC, e.name_zh ASC, e.slug ASC;"

            return try conn.query(sql, arguments: args).map { try Exercise.from(row: $0) }
        }

        var filtered = candidates
        if let muscle {
            filtered = filtered.filter { ex in
                ex.primaryMuscles.contains(muscle) || ex.secondaryMuscles.contains(muscle)
            }
        }
        if let equipment, !equipment.isEmpty {
            let target = equipment.lowercased()
            filtered = filtered.filter { ex in
                ex.equipment.contains { $0.lowercased() == target }
            }
        }
        if let limit {
            let safeLimit = max(0, limit)
            if filtered.count > safeLimit {
                return Array(filtered.prefix(safeLimit))
            }
        }
        return filtered
    }

    public func observeAll() -> AsyncStream<[Exercise]> {
        let db = self.db
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // Subscribe BEFORE reading initial snapshot so concurrent writes are never lost
            let changes = db.observeChanges()
            let initial = (try? ExerciseRepository(db: db).search(query: nil, muscle: nil, equipment: nil, difficulty: nil, limit: nil)) ?? []
            continuation.yield(initial)

            let task = Task {
                for await _ in changes {
                    let updated = (try? ExerciseRepository(db: db).search(query: nil, muscle: nil, equipment: nil, difficulty: nil, limit: nil)) ?? []
                    continuation.yield(updated)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func shouldUseFTS5(_ input: String) -> Bool {
        // Use LIKE for CJK characters or punctuation-heavy strings (e.g. "90/90", "pull-up", quotes)
        // because SQLite unicode61 does not segment unspaced Chinese and splits on punctuation.
        for scalar in input.unicodeScalars {
            if scalar.value >= 0x2E80 { return false }
            let isAllowed = CharacterSet.alphanumerics.contains(scalar) || CharacterSet.whitespaces.contains(scalar)
            if !isAllowed { return false }
        }
        return true
    }

    private static func buildSafeFTS5Query(_ input: String) -> String? {
        let tokens = input
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.replacingOccurrences(of: "\"", with: "") }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " ")
    }

    private static func escapeLike(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
