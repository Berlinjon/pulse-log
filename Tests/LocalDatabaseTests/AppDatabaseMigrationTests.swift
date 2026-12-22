import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase

@Suite("AppDatabase Migration Tests")
struct AppDatabaseMigrationTests {
    @Test("Migration creates all tables, FTS5, and enables WAL + foreign keys on disk")
    func testMigrationCreatesAllTablesAndWALOnDisk() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dbPath = tmpDir.appendingPathComponent("pulselog.sqlite").path
        let db = try AppDatabase.open(atPath: dbPath)

        let journalMode: String = try db.read { conn in
            try conn.queryScalarString("PRAGMA journal_mode;") ?? ""
        }
        #expect(journalMode.lowercased() == "wal")

        let foreignKeys: Int = try db.read { conn in
            try conn.queryScalarInt("PRAGMA foreign_keys;") ?? 0
        }
        #expect(foreignKeys == 1)

        let existingTables: Set<String> = try db.read { conn in
            let rows = try conn.query("SELECT name FROM sqlite_master WHERE type = 'table';")
            return Set(rows.compactMap { $0.string("name") })
        }

        let expectedTables: Set<String> = [
            "schema_migrations",
            "user_profile",
            "exercises",
            "exercises_fts",
            "workout_templates",
            "workout_template_items",
            "workout_sessions",
            "workout_sets",
            "food_items",
            "meal_entries",
            "water_logs",
            "body_metrics",
            "sleep_logs",
            "external_activities",
            "catalog_meta",
        ]
        #expect(expectedTables.isSubset(of: existingTables))

        let appliedMigrations: [String] = try db.read { conn in
            try conn.query("SELECT identifier FROM schema_migrations ORDER BY identifier;")
                .compactMap { $0.string("identifier") }
        }
        #expect(appliedMigrations == AppDatabase.knownMigrations)

        // Verify birth_month persists cleanly through UserProfileRepository
        let profileRepo = UserProfileRepository(db: db)
        var profile = try profileRepo.fetchOrCreateDefault()
        profile.birthYear = 1994
        profile.birthMonth = 11
        try profileRepo.update(profile)
        let reloaded = try profileRepo.fetchOrCreateDefault()
        #expect(reloaded.birthYear == 1994)
        #expect(reloaded.birthMonth == 11)
    }

    @Test("Partial unique index allows multiple manual NULL external_ids but deduplicates HealthKit")
    func testPartialUniqueIndexAllowsMultipleManualNullExternalIdsButDeduplicatesHealthKit() throws {
        let db = try AppDatabase.makeInMemory()

        try db.write { conn in
            let sql = """
            INSERT INTO body_metrics
            (id, date_key, metric_type, value, unit, source, external_id, created_at, updated_at, deleted_at, sync_status)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
            """
            try conn.execute(sql, arguments: [
                .text("m1"), .text("2026-12-21"), .text("weight_kg"), .double(75.0),
                .text("kg"), .text("manual"), .null, .int64(1000), .int64(1000)
            ])
            try conn.execute(sql, arguments: [
                .text("m2"), .text("2026-12-21"), .text("weight_kg"), .double(74.8),
                .text("kg"), .text("manual"), .null, .int64(2000), .int64(2000)
            ])
            try conn.execute(sql, arguments: [
                .text("hk1"), .text("2026-12-21"), .text("weight_kg"), .double(74.9),
                .text("kg"), .text("healthkit"), .text("hk-uuid-1"), .int64(3000), .int64(3000)
            ])
        }

        let count: Int = try db.read { conn in
            try conn.queryScalarInt("SELECT COUNT(*) FROM body_metrics;") ?? 0
        }
        #expect(count == 3)

        #expect(throws: SQLiteError.self) {
            try db.write { conn in
                try conn.execute(
                    """
                    INSERT INTO body_metrics
                    (id, date_key, metric_type, value, unit, source, external_id, created_at, updated_at, deleted_at, sync_status)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 'pending');
                    """,
                    arguments: [
                        .text("hk2"), .text("2026-12-21"), .text("weight_kg"), .double(74.7),
                        .text("kg"), .text("healthkit"), .text("hk-uuid-1"), .int64(4000), .int64(4000)
                    ]
                )
            }
        }
    }

    @Test("Exercises FTS5 triggers stay synced on insert and update")
    func testExercisesFTS5TriggersStaySyncedOnInsertAndUpdate() throws {
        let db = try AppDatabase.makeInMemory()

        try db.write { conn in
            try conn.execute(
                """
                INSERT INTO exercises
                (id, slug, name_zh, name_en, aliases_text, description_zh, primary_muscles_json, secondary_muscles_json,
                 equipment_json, movement_pattern_json, difficulty, tracking_type, met, is_custom, created_at, updated_at, deleted_at, sync_status)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1000, 1000, NULL, 'synced');
                """,
                arguments: [
                    .text("ex-1"), .text("goblet-squat"), .text("哑铃高脚杯深蹲"), .text("Dumbbell Goblet Squat"),
                    .text("高脚杯深蹲 Goblet Squat"), .text("双手持哑铃深蹲"),
                    .text("[\"Quadriceps\",\"Glutes\"]"), .text("[\"Core\"]"),
                    .text("[\"Dumbbell\"]"), .text("[\"Squat\"]"),
                    .text("beginner"), .text("weighted_reps"), .double(5.5)
                ]
            )
        }

        let hit1: [String] = try db.read { conn in
            try conn.query(
                """
                SELECT e.slug FROM exercises e
                JOIN exercises_fts f ON e.rowid = f.rowid
                WHERE exercises_fts MATCH ?;
                """,
                arguments: [.text("\"Goblet\"*")]
            ).compactMap { $0.string("slug") }
        }
        #expect(hit1 == ["goblet-squat"])

        try db.write { conn in
            try conn.execute(
                "UPDATE exercises SET aliases_text = ? WHERE id = ?;",
                arguments: [.text("酒杯深蹲 Kettlebell Goblet"), .text("ex-1")]
            )
        }

        let hit2: [String] = try db.read { conn in
            try conn.query(
                """
                SELECT e.slug FROM exercises e
                JOIN exercises_fts f ON e.rowid = f.rowid
                WHERE exercises_fts MATCH ?;
                """,
                arguments: [.text("\"Kettlebell\"*")]
            ).compactMap { $0.string("slug") }
        }
        #expect(hit2 == ["goblet-squat"])
    }

    @Test("queryScalarInt and queryScalarString throw SQLiteError instead of returning nil on SQLite errors")
    func testQueryScalarThrowsOnCorruptOrConstraintStepError() throws {
        let db = try AppDatabase.makeInMemory()
        // Trigger a runtime step error (NOT prepare error) via SQLite RAISE(ABORT, ...)
        try db.write { conn in
            try conn.executeScript("""
            CREATE TABLE fail_trigger (id INT);
            CREATE TRIGGER fail_before_insert BEFORE INSERT ON fail_trigger BEGIN
                SELECT RAISE(ABORT, 'forced step failure');
            END;
            """)
        }

        #expect(throws: SQLiteError.self) {
            _ = try db.read { conn in
                try conn.queryScalarInt("INSERT INTO fail_trigger VALUES (1) RETURNING id;")
            }
        }
        #expect(throws: SQLiteError.self) {
            _ = try db.read { conn in
                try conn.queryScalarString("INSERT INTO fail_trigger VALUES (1) RETURNING CAST(id AS TEXT);")
            }
        }
    }
}
