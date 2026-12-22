import Foundation
import CoreDomain

public enum BackupError: Error, Equatable, Sendable {
    case invalidSQLiteFile
    case integrityCheckFailed
    case incompatibleSchemaVersion(found: String?, expected: String)
    case missingRequiredTables([String])
    case inMemoryDatabaseUnsupported
    case sidecarCleanupFailed(String)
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
    private static let requiredDomainTables: Set<String> = [
        "schema_migrations",
        "catalog_meta",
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
    ]

    public init() {}

    /// WAL-safe atomic SQLite backup: writes to a temporary sibling file first and replaces `destinationURL`
    /// only after backup succeeds, so an existing backup is never lost on error.
    public func exportSQLiteBackup(from db: AppDatabase, to destinationURL: URL) throws {
        let fm = FileManager.default
        let dir = destinationURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let tempURL = dir.appendingPathComponent(".pulselog-export-\(UUID().uuidString).sqlite")
        defer { try? fm.removeItem(at: tempURL) }

        try db.backup(to: tempURL.path)

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: destinationURL)
        }
    }

    /// Validates SQLite regular file + magic header, `PRAGMA integrity_check`, `schema_migrations` version,
    /// and presence of all required domain tables.
    public func validateSQLiteBackup(at sourceURL: URL) throws {
        try verifyRegularSQLiteHeader(at: sourceURL)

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

        let existingTables: Set<String>
        do {
            existingTables = Set(
                try conn.query("SELECT name FROM sqlite_master WHERE type = 'table';")
                    .compactMap { $0.string("name") }
            )
        } catch {
            throw BackupError.integrityCheckFailed
        }

        guard existingTables.contains("schema_migrations") else {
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
        guard !applied.isEmpty, applied.contains(AppDatabase.v1SchemaVersion) else {
            throw BackupError.incompatibleSchemaVersion(found: applied.last, expected: AppDatabase.currentSchemaVersion)
        }

        let missing = Self.requiredDomainTables.subtracting(existingTables)
        if !missing.isEmpty {
            throw BackupError.missingRequiredTables(missing.sorted())
        }
    }

    /// Convenience overload that safely closes the live `AppDatabase` handle before replacing its backing file.
    public func restoreSQLiteBackup(from sourceURL: URL, replacing liveDB: AppDatabase) throws -> AppDatabase {
        guard let dbPath = liveDB.databasePath else {
            throw BackupError.inMemoryDatabaseUnsupported
        }
        // Snapshot & validate before closing the live DB so invalid backups never disrupt an active session
        let stagedURL = try createValidatedStandaloneStage(from: sourceURL, in: URL(fileURLWithPath: dbPath).deletingLastPathComponent())
        defer { try? FileManager.default.removeItem(at: stagedURL) }

        liveDB.close()
        return try swapAndOpen(stagedURL: stagedURL, targetPath: dbPath)
    }

    /// Snapshots `sourceURL` (preserving any WAL frames if source is WAL-mode) into a standalone staged file,
    /// validates integrity + schema + tables on the staged file, swaps atomically with rollback protection,
    /// strictly cleans `-wal`/`-shm` sidecars, and reopens a fresh `AppDatabase`.
    public func restoreSQLiteBackup(from sourceURL: URL, replacing dbPath: String) throws -> AppDatabase {
        guard !dbPath.isEmpty && dbPath != ":memory:" else {
            throw BackupError.inMemoryDatabaseUnsupported
        }
        let parentDir = URL(fileURLWithPath: dbPath).deletingLastPathComponent()
        let stagedURL = try createValidatedStandaloneStage(from: sourceURL, in: parentDir)
        defer { try? FileManager.default.removeItem(at: stagedURL) }

        return try swapAndOpen(stagedURL: stagedURL, targetPath: dbPath)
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

    // MARK: - Private Restore Helpers

    private func verifyRegularSQLiteHeader(at url: URL) throws {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else {
            throw BackupError.invalidSQLiteFile
        }
        let header: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            header = try handle.read(upToCount: 16) ?? Data()
        } catch {
            throw BackupError.invalidSQLiteFile
        }
        guard header == Self.sqliteMagicHeader else {
            throw BackupError.invalidSQLiteFile
        }
    }

    private func createValidatedStandaloneStage(from sourceURL: URL, in parentDir: URL) throws -> URL {
        try verifyRegularSQLiteHeader(at: sourceURL)

        let fm = FileManager.default
        if !fm.fileExists(atPath: parentDir.path) {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
        let stagedURL = parentDir.appendingPathComponent(".pulselog-restore-\(UUID().uuidString).sqlite")

        // Use SQLite online backup API so WAL-mode sources include all committed WAL frames atomically
        let sourceConn: SQLiteConnection
        do {
            sourceConn = try SQLiteConnection(path: sourceURL.path, readOnly: true)
        } catch {
            throw BackupError.invalidSQLiteFile
        }
        do {
            try sourceConn.backup(to: stagedURL.path)
            sourceConn.close()
        } catch {
            sourceConn.close()
            try? fm.removeItem(at: stagedURL)
            throw BackupError.integrityCheckFailed
        }

        do {
            try validateSQLiteBackup(at: stagedURL)
        } catch {
            try? fm.removeItem(at: stagedURL)
            throw error
        }
        return stagedURL
    }

    private func swapAndOpen(stagedURL: URL, targetPath: String) throws -> AppDatabase {
        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: targetPath)
        let rollbackURL = targetURL.deletingLastPathComponent()
            .appendingPathComponent(".pulselog-rollback-\(UUID().uuidString).sqlite")

        let hadOriginal = fm.fileExists(atPath: targetPath)
        if hadOriginal {
            try fm.moveItem(at: targetURL, to: rollbackURL)
        }

        do {
            // Strictly remove stale WAL/SHM sidecars; throw if removal fails so old WAL frames cannot corrupt restored DB
            for suffix in ["-wal", "-shm"] {
                let sidecarPath = targetPath + suffix
                if fm.fileExists(atPath: sidecarPath) {
                    do {
                        try fm.removeItem(atPath: sidecarPath)
                    } catch {
                        throw BackupError.sidecarCleanupFailed(sidecarPath)
                    }
                }
            }

            try fm.moveItem(at: stagedURL, to: targetURL)
            let reopened = try AppDatabase.open(atPath: targetPath)
            if hadOriginal {
                try? fm.removeItem(at: rollbackURL)
            }
            return reopened
        } catch {
            // Roll back to previous live DB on any failure during swap or reopen
            if hadOriginal {
                try? fm.removeItem(at: targetURL)
                try? fm.moveItem(at: rollbackURL, to: targetURL)
            }
            throw error
        }
    }
}
