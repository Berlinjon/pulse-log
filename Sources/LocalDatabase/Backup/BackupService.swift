import Foundation
import CoreDomain

public enum BackupError: Error, Equatable, Sendable {
    case invalidSQLiteFile
    case integrityCheckFailed
    case incompatibleSchemaVersion(found: String?, expected: String)
    case inMemoryDatabaseUnsupported
}

public struct PulseLogJSONArchive: Codable, Sendable, Equatable {
    public let schemaVersion: String
    public let exportedAtISO8601: String
    public let userProfile: UserProfile?
    public let customExercises: [Exercise]
    public let workoutTemplates: [WorkoutTemplate]
    public let workoutTemplateItems: [WorkoutTemplateItem]
    public let workoutSessions: [WorkoutSession]
    public let workoutSets: [WorkoutSet]
    public let userFoodItems: [FoodItem]
    public let mealEntries: [MealEntry]
    public let waterLogs: [WaterLog]
    public let bodyMetrics: [BodyMetric]
    public let sleepLogs: [SleepLog]
    public let externalActivities: [ExternalActivity]
}

public struct BackupService: Sendable {
    private static let sqliteMagicHeader = Data("SQLite format 3\0".utf8)

    public init() {}

    /// WAL-safe online SQLite backup using SQLite's native backup API.
    public func exportSQLiteBackup(from db: AppDatabase, to destinationURL: URL) throws {
        let fm = FileManager.default
        let dir = destinationURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        try db.backup(to: destinationURL.path)
    }

    /// Validates SQLite file magic header, `PRAGMA integrity_check`, and `schema_migrations` compatibility.
    public func validateSQLiteBackup(at sourceURL: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw BackupError.invalidSQLiteFile
        }

        let handle = try FileHandle(forReadingFrom: sourceURL)
        let header = handle.readData(ofLength: 16)
        try? handle.close()
        guard header == Self.sqliteMagicHeader else {
            throw BackupError.invalidSQLiteFile
        }

        let conn: SQLiteConnection
        do {
            conn = try SQLiteConnection(path: sourceURL.path, readOnly: true)
        } catch {
            throw BackupError.invalidSQLiteFile
        }
        defer { conn.close() }

        let integrity: String?
        do {
            integrity = try conn.queryScalarString("PRAGMA integrity_check;")
        } catch {
            throw BackupError.integrityCheckFailed
        }
        guard integrity?.lowercased() == "ok" else {
            throw BackupError.integrityCheckFailed
        }

        let hasMigrationsTable = (try? conn.queryScalarInt(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'schema_migrations';"
        )) ?? 0
        guard hasMigrationsTable == 1 else {
            throw BackupError.incompatibleSchemaVersion(found: nil, expected: AppDatabase.currentSchemaVersion)
        }

        let applied: [String]
        do {
            applied = try conn.query("SELECT identifier FROM schema_migrations ORDER BY applied_at ASC;")
                .compactMap { $0.string("identifier") }
        } catch {
            throw BackupError.incompatibleSchemaVersion(found: nil, expected: AppDatabase.currentSchemaVersion)
        }

        let knownSet = Set(AppDatabase.knownMigrations)
        if let unknown = applied.first(where: { !knownSet.contains($0) }) {
            throw BackupError.incompatibleSchemaVersion(found: unknown, expected: AppDatabase.currentSchemaVersion)
        }
        guard applied.contains(AppDatabase.currentSchemaVersion) else {
            throw BackupError.incompatibleSchemaVersion(found: applied.last, expected: AppDatabase.currentSchemaVersion)
        }
    }

    /// Validates `sourceURL`, stages a clean copy, atomically swaps the live database file,
    /// clears stale `-wal` / `-shm` sidecars, and reopens a fresh `AppDatabase`.
    public func restoreSQLiteBackup(from sourceURL: URL, replacing dbPath: String) throws -> AppDatabase {
        guard !dbPath.isEmpty && dbPath != ":memory:" else {
            throw BackupError.inMemoryDatabaseUnsupported
        }
        try validateSQLiteBackup(at: sourceURL)

        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: dbPath)
        let parentDir = targetURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parentDir.path) {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let stagedURL = parentDir.appendingPathComponent(".pulselog-restore-\(UUID().uuidString).sqlite")
        try fm.copyItem(at: sourceURL, to: stagedURL)
        defer { try? fm.removeItem(at: stagedURL) }

        if fm.fileExists(atPath: targetURL.path) {
            _ = try fm.replaceItemAt(targetURL, withItemAt: stagedURL)
        } else {
            try fm.moveItem(at: stagedURL, to: targetURL)
        }

        // Remove stale WAL/SHM sidecar files from the previous DB instance
        for suffix in ["-wal", "-shm"] {
            let sidecarPath = dbPath + suffix
            if fm.fileExists(atPath: sidecarPath) {
                try? fm.removeItem(atPath: sidecarPath)
            }
        }

        return try AppDatabase.open(atPath: dbPath)
    }

    /// Exports all user data tables as a human-readable versioned JSON archive (excluding static MoveKit catalog rows).
    public func exportJSONArchive(from db: AppDatabase, exportedAt: Date = Date()) throws -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let archive: PulseLogJSONArchive = try db.read { conn in
            let profile = try conn.queryOne(
                "SELECT * FROM user_profile WHERE id = ? AND deleted_at IS NULL LIMIT 1;",
                arguments: [.text(UserProfile.singletonId)]
            ).map { try UserProfile.from(row: $0) }

            let customExercises = try conn.query(
                "SELECT * FROM exercises WHERE is_custom = 1 ORDER BY created_at ASC;"
            ).map { try Exercise.from(row: $0) }

            let templates = try conn.query(
                "SELECT * FROM workout_templates ORDER BY created_at ASC;"
            ).map { try WorkoutTemplate.from(row: $0) }

            let templateItems = try conn.query(
                "SELECT * FROM workout_template_items ORDER BY template_id ASC, order_index ASC;"
            ).map { try WorkoutTemplateItem.from(row: $0) }

            let sessions = try conn.query(
                "SELECT * FROM workout_sessions ORDER BY started_at ASC;"
            ).map { try WorkoutSession.from(row: $0) }

            let sets = try conn.query(
                "SELECT * FROM workout_sets ORDER BY session_id ASC, order_index ASC, set_number ASC;"
            ).map { try WorkoutSet.from(row: $0) }

            let userFoods = try conn.query(
                "SELECT * FROM food_items WHERE is_custom = 1 OR is_favorite = 1 ORDER BY created_at ASC;"
            ).map { try FoodItem.from(row: $0) }

            let meals = try conn.query(
                "SELECT * FROM meal_entries ORDER BY date_key ASC, created_at ASC;"
            ).map { try MealEntry.from(row: $0) }

            let waters = try conn.query(
                "SELECT * FROM water_logs ORDER BY date_key ASC, logged_at ASC;"
            ).map { try WaterLog.from(row: $0) }

            let bodyMetrics = try conn.query(
                "SELECT * FROM body_metrics ORDER BY date_key ASC, created_at ASC;"
            ).map { try BodyMetric.from(row: $0) }

            let sleepLogs = try conn.query(
                "SELECT * FROM sleep_logs ORDER BY date_key ASC, start_at ASC;"
            ).map { try SleepLog.from(row: $0) }

            let externalActivities = try conn.query(
                "SELECT * FROM external_activities ORDER BY date_key ASC, started_at ASC;"
            ).map { try ExternalActivity.from(row: $0) }

            return PulseLogJSONArchive(
                schemaVersion: AppDatabase.currentSchemaVersion,
                exportedAtISO8601: formatter.string(from: exportedAt),
                userProfile: profile,
                customExercises: customExercises,
                workoutTemplates: templates,
                workoutTemplateItems: templateItems,
                workoutSessions: sessions,
                workoutSets: sets,
                userFoodItems: userFoods,
                mealEntries: meals,
                waterLogs: waters,
                bodyMetrics: bodyMetrics,
                sleepLogs: sleepLogs,
                externalActivities: externalActivities
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }
}
