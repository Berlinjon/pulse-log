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

    @Test("Upgrading an existing v1 SQLite database to v2 adds birth_month without losing profile data and is idempotent")
    func testUpgradeFromLegacyV1DatabaseToV2PreservesUserDataAndIsIdempotent() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-v1-to-v2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dbPath = tmpDir.appendingPathComponent("legacy-v1.sqlite").path

        // Seed a realistic v1-only SQLite database (no birth_month column on user_profile)
        do {
            let legacyConn = try SQLiteConnection(path: dbPath)
            defer { legacyConn.close() }
            try legacyConn.executeScript("""
            CREATE TABLE schema_migrations (
                identifier TEXT PRIMARY KEY NOT NULL,
                applied_at INTEGER NOT NULL
            );
            INSERT INTO schema_migrations (identifier, applied_at) VALUES ('v1_initial', 1000);

            CREATE TABLE user_profile (
                id TEXT PRIMARY KEY NOT NULL,
                biological_sex TEXT,
                birth_year INTEGER,
                height_cm REAL,
                activity_level TEXT,
                goal_type TEXT,
                target_weight_kg REAL,
                daily_kcal_target INTEGER NOT NULL DEFAULT 2000,
                protein_target_g INTEGER NOT NULL DEFAULT 150,
                carbs_target_g INTEGER NOT NULL DEFAULT 200,
                fat_target_g INTEGER NOT NULL DEFAULT 65,
                daily_water_ml_target INTEGER NOT NULL DEFAULT 2000,
                daily_sleep_min_target INTEGER NOT NULL DEFAULT 450,
                default_rest_sec INTEGER NOT NULL DEFAULT 90,
                unit_system TEXT NOT NULL DEFAULT 'metric',
                onboarding_dismissed INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL,
                deleted_at INTEGER,
                sync_status TEXT NOT NULL DEFAULT 'pending'
            );
            """)
            try legacyConn.execute(
                """
                INSERT INTO user_profile
                    (id, biological_sex, birth_year, height_cm, daily_kcal_target, daily_water_ml_target, onboarding_dismissed, created_at, updated_at, sync_status)
                VALUES
                    (?, 'male', 1995, 178.0, 2150, 2400, 1, 1000, 2000, 'synced');
                """,
                arguments: [.text(UserProfile.singletonId)]
            )
        }

        // Open with current AppDatabase -> should apply v2_birth_month without losing legacy data
        let upgraded = try AppDatabase.open(atPath: dbPath)
        let appliedMigrations: [String] = try upgraded.read { conn in
            try conn.query("SELECT identifier FROM schema_migrations ORDER BY identifier;")
                .compactMap { $0.string("identifier") }
        }
        #expect(appliedMigrations == AppDatabase.knownMigrations)

        let repo = UserProfileRepository(db: upgraded)
        var profile = try repo.fetchOrCreateDefault()
        #expect(profile.birthYear == 1995)
        #expect(profile.birthMonth == nil)
        #expect(profile.dailyKcalTarget == 2150)
        #expect(profile.dailyWaterMlTarget == 2400)
        #expect(profile.onboardingDismissed == true)

        // Persist birthMonth and verify reopening is idempotent
        profile.birthMonth = 8
        try repo.update(profile)
        upgraded.close()

        let reopened = try AppDatabase.open(atPath: dbPath)
        defer { reopened.close() }
        let reloaded = try UserProfileRepository(db: reopened).fetchOrCreateDefault()
        #expect(reloaded.birthYear == 1995)
        #expect(reloaded.birthMonth == 8)
        #expect(reloaded.dailyKcalTarget == 2150)
    }
}
