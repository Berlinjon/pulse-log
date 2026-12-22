import Foundation
import CoreDomain

public final class AppDatabase: @unchecked Sendable {
    public static let v1SchemaVersion = "v1_initial"
    public static let v2BirthMonthVersion = "v2_birth_month"
    public static let currentSchemaVersion = v2BirthMonthVersion
    public static let knownMigrations: [String] = [v1SchemaVersion, v2BirthMonthVersion]

    public let databasePath: String?
    private let queue = DispatchQueue(label: "com.pulselog.localdatabase.serial")
    private let connection: SQLiteConnection
    private let observerLock = NSLock()
    private var changeContinuations: [UUID: AsyncStream<Void>.Continuation] = [:]

    private init(connection: SQLiteConnection, path: String?) throws {
        self.connection = connection
        self.databasePath = path
        try migrate()
    }

    public static func open(atPath path: String) throws -> AppDatabase {
        let dir = (path as NSString).deletingLastPathComponent
        if !dir.isEmpty && !FileManager.default.fileExists(atPath: dir) {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
        let conn = try SQLiteConnection(path: path)
        try conn.executeScript("""
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA foreign_keys = ON;
        PRAGMA busy_timeout = 5000;
        """)
        return try AppDatabase(connection: conn, path: path)
    }

    public static func makeInMemory() throws -> AppDatabase {
        let conn = try SQLiteConnection(path: ":memory:")
        try conn.executeScript("PRAGMA foreign_keys = ON;")
        return try AppDatabase(connection: conn, path: nil)
    }

    public func close() {
        queue.sync {
            connection.close()
        }
        observerLock.lock()
        let continuations = Array(changeContinuations.values)
        changeContinuations.removeAll()
        observerLock.unlock()
        for c in continuations { c.finish() }
    }

    public func read<T>(_ body: (SQLiteConnection) throws -> T) throws -> T {
        try queue.sync {
            try body(connection)
        }
    }

    @discardableResult
    public func write<T>(_ body: (SQLiteConnection) throws -> T) throws -> T {
        let result: T = try queue.sync {
            try connection.transaction(body)
        }
        notifyChangeObservers()
        return result
    }

    public func backup(to destinationPath: String) throws {
        try queue.sync {
            try connection.backup(to: destinationPath)
        }
    }

    public func observeChanges() -> AsyncStream<Void> {
        let token = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            observerLock.lock()
            changeContinuations[token] = continuation
            observerLock.unlock()

            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.observerLock.lock()
                self.changeContinuations.removeValue(forKey: token)
                self.observerLock.unlock()
            }
        }
    }

    private func notifyChangeObservers() {
        observerLock.lock()
        let continuations = Array(changeContinuations.values)
        observerLock.unlock()
        for c in continuations {
            c.yield(())
        }
    }

    private func migrate() throws {
        try queue.sync {
            try connection.executeScript("""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                identifier TEXT PRIMARY KEY NOT NULL,
                applied_at INTEGER NOT NULL
            );
            """)

            let applied = Set(
                try connection.query("SELECT identifier FROM schema_migrations;")
                    .compactMap { $0.string("identifier") }
            )

            if !applied.contains(Self.v1SchemaVersion) {
                try connection.transaction { conn in
                    try conn.executeScript(Self.v1InitialMigrationSQL)
                    try conn.execute(
                        "INSERT INTO schema_migrations (identifier, applied_at) VALUES (?, ?);",
                        arguments: [.text(Self.v1SchemaVersion), .int64(DateKey.nowUnixMs())]
                    )
                }
            }

            if !applied.contains(Self.v2BirthMonthVersion) {
                try connection.transaction { conn in
                    let existingCols = Set(
                        try conn.query("PRAGMA table_info(user_profile);")
                            .compactMap { $0.string("name") }
                    )
                    if !existingCols.contains("birth_month") {
                        try conn.execute("ALTER TABLE user_profile ADD COLUMN birth_month INTEGER;")
                    }
                    try conn.execute(
                        "INSERT INTO schema_migrations (identifier, applied_at) VALUES (?, ?);",
                        arguments: [.text(Self.v2BirthMonthVersion), .int64(DateKey.nowUnixMs())]
                    )
                }
            }
        }
    }

    private static let v1InitialMigrationSQL = """
    CREATE TABLE IF NOT EXISTS catalog_meta (
        key TEXT PRIMARY KEY NOT NULL,
        value TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS user_profile (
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

    CREATE TABLE IF NOT EXISTS exercises (
        id TEXT PRIMARY KEY NOT NULL,
        slug TEXT NOT NULL UNIQUE,
        name_zh TEXT NOT NULL,
        name_en TEXT NOT NULL,
        aliases_text TEXT NOT NULL DEFAULT '',
        description_zh TEXT NOT NULL DEFAULT '',
        primary_muscles_json TEXT NOT NULL DEFAULT '[]',
        secondary_muscles_json TEXT NOT NULL DEFAULT '[]',
        equipment_json TEXT NOT NULL DEFAULT '[]',
        movement_pattern_json TEXT NOT NULL DEFAULT '[]',
        difficulty TEXT NOT NULL DEFAULT 'intermediate',
        tracking_type TEXT NOT NULL DEFAULT 'weighted_reps',
        met REAL NOT NULL DEFAULT 5.0,
        is_custom INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );

    CREATE INDEX IF NOT EXISTS idx_exercises_deleted ON exercises(deleted_at);
    CREATE INDEX IF NOT EXISTS idx_exercises_difficulty ON exercises(difficulty);

    CREATE VIRTUAL TABLE IF NOT EXISTS exercises_fts USING fts5(
        name_zh,
        name_en,
        aliases_text,
        content='exercises',
        content_rowid='rowid'
    );

    CREATE TRIGGER IF NOT EXISTS exercises_ai AFTER INSERT ON exercises BEGIN
        INSERT INTO exercises_fts(rowid, name_zh, name_en, aliases_text)
        VALUES (new.rowid, new.name_zh, new.name_en, new.aliases_text);
    END;

    CREATE TRIGGER IF NOT EXISTS exercises_ad AFTER DELETE ON exercises BEGIN
        INSERT INTO exercises_fts(exercises_fts, rowid, name_zh, name_en, aliases_text)
        VALUES ('delete', old.rowid, old.name_zh, old.name_en, old.aliases_text);
    END;

    CREATE TRIGGER IF NOT EXISTS exercises_au AFTER UPDATE ON exercises BEGIN
        INSERT INTO exercises_fts(exercises_fts, rowid, name_zh, name_en, aliases_text)
        VALUES ('delete', old.rowid, old.name_zh, old.name_en, old.aliases_text);
        INSERT INTO exercises_fts(rowid, name_zh, name_en, aliases_text)
        VALUES (new.rowid, new.name_zh, new.name_en, new.aliases_text);
    END;

    CREATE TABLE IF NOT EXISTS workout_templates (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        notes TEXT,
        is_starter INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );

    CREATE TABLE IF NOT EXISTS workout_template_items (
        id TEXT PRIMARY KEY NOT NULL,
        template_id TEXT NOT NULL REFERENCES workout_templates(id) ON DELETE CASCADE,
        exercise_id TEXT NOT NULL REFERENCES exercises(id),
        order_index INTEGER NOT NULL,
        default_sets INTEGER NOT NULL DEFAULT 3,
        default_reps INTEGER,
        default_rest_sec INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_template_items_template ON workout_template_items(template_id, order_index);

    CREATE TABLE IF NOT EXISTS workout_sessions (
        id TEXT PRIMARY KEY NOT NULL,
        template_id TEXT REFERENCES workout_templates(id),
        title TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        total_volume_kg REAL NOT NULL DEFAULT 0,
        estimated_kcal INTEGER,
        notes TEXT,
        external_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_workout_sessions_started ON workout_sessions(started_at);
    CREATE INDEX IF NOT EXISTS idx_workout_sessions_sync ON workout_sessions(sync_status, deleted_at);

    CREATE TABLE IF NOT EXISTS workout_sets (
        id TEXT PRIMARY KEY NOT NULL,
        session_id TEXT NOT NULL REFERENCES workout_sessions(id) ON DELETE CASCADE,
        exercise_id TEXT NOT NULL REFERENCES exercises(id),
        order_index INTEGER NOT NULL,
        set_number INTEGER NOT NULL,
        set_type TEXT NOT NULL DEFAULT 'working',
        weight_kg REAL,
        reps INTEGER,
        duration_sec INTEGER,
        distance_m REAL,
        rpe REAL,
        is_completed INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_workout_sets_session ON workout_sets(session_id, order_index, set_number);
    CREATE INDEX IF NOT EXISTS idx_workout_sets_exercise ON workout_sets(exercise_id, deleted_at);

    CREATE TABLE IF NOT EXISTS food_items (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        kcal_per_100g REAL NOT NULL,
        protein_g REAL NOT NULL,
        carbs_g REAL NOT NULL,
        fat_g REAL NOT NULL,
        default_serving_label TEXT NOT NULL DEFAULT '100克',
        default_serving_g REAL NOT NULL DEFAULT 100,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_custom INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_food_items_name ON food_items(name);
    CREATE INDEX IF NOT EXISTS idx_food_items_fav ON food_items(is_favorite, deleted_at);

    CREATE TABLE IF NOT EXISTS meal_entries (
        id TEXT PRIMARY KEY NOT NULL,
        date_key TEXT NOT NULL,
        meal_type TEXT NOT NULL,
        food_item_id TEXT REFERENCES food_items(id),
        food_name_snapshot TEXT NOT NULL,
        serving_grams REAL NOT NULL,
        kcal REAL NOT NULL,
        protein_g REAL NOT NULL DEFAULT 0,
        carbs_g REAL NOT NULL DEFAULT 0,
        fat_g REAL NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_meal_entries_date ON meal_entries(date_key, deleted_at);

    CREATE TABLE IF NOT EXISTS water_logs (
        id TEXT PRIMARY KEY NOT NULL,
        date_key TEXT NOT NULL,
        amount_ml INTEGER NOT NULL,
        logged_at INTEGER NOT NULL,
        external_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_water_logs_date ON water_logs(date_key, logged_at, deleted_at);

    CREATE TABLE IF NOT EXISTS body_metrics (
        id TEXT PRIMARY KEY NOT NULL,
        date_key TEXT NOT NULL,
        metric_type TEXT NOT NULL,
        value REAL NOT NULL,
        unit TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'manual',
        external_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_body_metrics_date ON body_metrics(date_key, metric_type, deleted_at);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_body_metrics_external
        ON body_metrics(source, external_id)
        WHERE external_id IS NOT NULL;

    CREATE TABLE IF NOT EXISTS sleep_logs (
        id TEXT PRIMARY KEY NOT NULL,
        date_key TEXT NOT NULL,
        start_at INTEGER NOT NULL,
        end_at INTEGER NOT NULL,
        total_minutes INTEGER NOT NULL,
        deep_minutes INTEGER,
        rem_minutes INTEGER,
        core_minutes INTEGER,
        source TEXT NOT NULL DEFAULT 'manual',
        external_id TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_sleep_logs_date ON sleep_logs(date_key, deleted_at);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_sleep_logs_external
        ON sleep_logs(source, external_id)
        WHERE external_id IS NOT NULL;

    CREATE TABLE IF NOT EXISTS external_activities (
        id TEXT PRIMARY KEY NOT NULL,
        date_key TEXT NOT NULL,
        activity_type TEXT NOT NULL,
        duration_sec INTEGER NOT NULL,
        active_kcal INTEGER,
        distance_m REAL,
        source TEXT NOT NULL DEFAULT 'healthkit',
        external_id TEXT,
        started_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        deleted_at INTEGER,
        sync_status TEXT NOT NULL DEFAULT 'pending'
    );
    CREATE INDEX IF NOT EXISTS idx_external_activities_date ON external_activities(date_key, deleted_at);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_external_activities_external
        ON external_activities(source, external_id)
        WHERE external_id IS NOT NULL;
    """
}
