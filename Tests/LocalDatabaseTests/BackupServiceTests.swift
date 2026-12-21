import Foundation
import Testing
@testable import CoreDomain
@testable import LocalDatabase

@Suite("BackupService Tests")
struct BackupServiceTests {
    @Test("Export SQLite backup and atomic restore recovers exact database state")
    func testExportAndAtomicRestoreRecoversExactDatabaseState() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let livePath = tmpDir.appendingPathComponent("live.sqlite").path
        let backupURL = tmpDir.appendingPathComponent("backup.sqlite")

        let db = try AppDatabase.open(atPath: livePath)
        let waterRepo = WaterRepository(db: db)
        let nutritionRepo = NutritionRepository(db: db)

        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 500, loggedAt: 1_000)
        _ = try nutritionRepo.addMealEntry(MealEntry(
            id: "meal-keep", dateKey: "2026-12-21", mealType: .lunch,
            foodItemId: nil, foodNameSnapshot: "牛肉饭", servingGrams: 400,
            kcal: 720, proteinG: 42, carbsG: 85, fatG: 18,
            createdAt: 1_000, updatedAt: 1_000
        ))

        let service = BackupService()
        try service.exportSQLiteBackup(from: db, to: backupURL)

        // Mutate live DB after backup
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 999, loggedAt: 2_000)
        try nutritionRepo.softDeleteMealEntry(id: "meal-keep", at: 3_000)
        #expect(try waterRepo.dailyWaterTotalMl(dateKey: "2026-12-21") == 1499)
        #expect(try nutritionRepo.fetchMealEntries(dateKey: "2026-12-21").isEmpty)

        db.close()

        // Restore backup atomically
        let restoredDB = try service.restoreSQLiteBackup(from: backupURL, replacing: livePath)
        defer { restoredDB.close() }

        let restoredWater = WaterRepository(db: restoredDB)
        let restoredNutrition = NutritionRepository(db: restoredDB)
        #expect(try restoredWater.dailyWaterTotalMl(dateKey: "2026-12-21") == 500)
        let meals = try restoredNutrition.fetchMealEntries(dateKey: "2026-12-21")
        #expect(meals.count == 1)
        #expect(meals[0].foodNameSnapshot == "牛肉饭")
    }

    @Test("Restore rejects corrupt or incompatible files without touching live database")
    func testRestoreRejectsCorruptOrIncompatibleFileWithoutTouchingLiveDB() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-corrupt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let livePath = tmpDir.appendingPathComponent("live.sqlite").path
        let db = try AppDatabase.open(atPath: livePath)
        let waterRepo = WaterRepository(db: db)
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 350, loggedAt: 1_000)

        let service = BackupService()

        // (a) Plain text / corrupt file
        let corruptURL = tmpDir.appendingPathComponent("not-a-db.sqlite")
        try "hello this is not sqlite".data(using: .utf8)!.write(to: corruptURL)
        #expect(throws: BackupError.self) {
            _ = try service.restoreSQLiteBackup(from: corruptURL, replacing: livePath)
        }

        // (b) Valid SQLite DB missing schema_migrations / v1_initial
        let incompatibleURL = tmpDir.appendingPathComponent("empty-other.sqlite")
        let otherConn = try SQLiteConnection(path: incompatibleURL.path)
        try otherConn.executeScript("CREATE TABLE dummy (id INT);")
        otherConn.close()
        #expect(throws: BackupError.self) {
            _ = try service.restoreSQLiteBackup(from: incompatibleURL, replacing: livePath)
        }

        // (c) Future unknown schema migration
        let futureURL = tmpDir.appendingPathComponent("future.sqlite")
        try service.exportSQLiteBackup(from: db, to: futureURL)
        let futureConn = try SQLiteConnection(path: futureURL.path)
        try futureConn.execute(
            "INSERT INTO schema_migrations (identifier, applied_at) VALUES ('v99_future', 99999);"
        )
        futureConn.close()
        #expect(throws: BackupError.self) {
            _ = try service.restoreSQLiteBackup(from: futureURL, replacing: livePath)
        }

        // Live database remains completely intact and readable
        #expect(try waterRepo.dailyWaterTotalMl(dateKey: "2026-12-21") == 350)
        db.close()
    }

    @Test("JSON archive export includes user data while excluding static MoveKit catalog rows")
    func testExportJSONArchiveContainsUserDataWithoutStaticCatalogBloat() throws {
        let db = try AppDatabase.makeInMemory()
        let exRepo = ExerciseRepository(db: db)
        let waterRepo = WaterRepository(db: db)

        try exRepo.upsertCatalogExercises([
            Exercise(
                id: "movekit-1", slug: "official-ex", nameZh: "官方动作", nameEn: "Official",
                aliases: [], descriptionZh: "", primaryMuscles: [.chest], secondaryMuscles: [],
                equipment: ["Barbell"], movementPatterns: ["Push"], difficulty: "beginner",
                trackingType: .weightedReps, met: 5.0, isCustom: false,
                createdAt: 1_000, updatedAt: 1_000, syncStatus: .synced
            )
        ])
        _ = try exRepo.createCustomExercise(Exercise(
            id: "custom-1", slug: "my-custom", nameZh: "我的动作", nameEn: "My Custom",
            aliases: [], descriptionZh: "", primaryMuscles: [.back], secondaryMuscles: [],
            equipment: ["Bodyweight"], movementPatterns: ["Pull"], difficulty: "intermediate",
            trackingType: .bodyweightReps, met: 6.0, isCustom: true,
            createdAt: 2_000, updatedAt: 2_000
        ))
        _ = try waterRepo.addWater(dateKey: "2026-12-21", amountMl: 250, loggedAt: 3_000)

        let service = BackupService()
        let jsonData = try service.exportJSONArchive(from: db)
        let archive = try JSONDecoder().decode(PulseLogJSONArchive.self, from: jsonData)

        #expect(archive.schemaVersion == AppDatabase.currentSchemaVersion)
        #expect(archive.customExercises.map(\.id) == ["custom-1"])
        #expect(archive.waterLogs.count == 1)
        #expect(archive.waterLogs[0].amountMl == 250)
    }

    @Test("Validate and restore reject directories, missing domain tables, and preserve WAL source data & existing exports")
    func testBackupSafetyEdgeCases() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-backup-safety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let service = BackupService()

        // 1. Directory must throw BackupError.invalidSQLiteFile (never NSFileHandle crash)
        #expect(throws: BackupError.invalidSQLiteFile) {
            try service.validateSQLiteBackup(at: tmpDir)
        }

        // 2. DB with schema_migrations('v1_initial') but missing domain tables must fail validation
        let partialURL = tmpDir.appendingPathComponent("partial-schema.sqlite")
        let partialConn = try SQLiteConnection(path: partialURL.path)
        try partialConn.executeScript("""
            CREATE TABLE schema_migrations (identifier TEXT PRIMARY KEY, applied_at INTEGER NOT NULL);
            INSERT INTO schema_migrations VALUES ('v1_initial', 1000);
        """)
        partialConn.close()
        #expect(throws: BackupError.self) {
            try service.validateSQLiteBackup(at: partialURL)
        }

        // 3. Failed exportSQLiteBackup must NOT delete an existing valid backup at destinationURL
        let livePath = tmpDir.appendingPathComponent("live.sqlite").path
        let destURL = tmpDir.appendingPathComponent("existing-backup.sqlite")
        let db = try AppDatabase.open(atPath: livePath)
        _ = try WaterRepository(db: db).addWater(dateKey: "2026-12-21", amountMl: 400, loggedAt: 1_000)
        try service.exportSQLiteBackup(from: db, to: destURL)
        let originalBytes = try Data(contentsOf: destURL)

        db.close() // closed DB forces export failure
        #expect(throws: Error.self) {
            try service.exportSQLiteBackup(from: db, to: destURL)
        }
        #expect(try Data(contentsOf: destURL) == originalBytes)

        // 4. Restoring a WAL-mode source SQLite file preserves committed WAL frames
        let walSourcePath = tmpDir.appendingPathComponent("wal-source.sqlite").path
        let walSourceDB = try AppDatabase.open(atPath: walSourcePath)
        _ = try WaterRepository(db: walSourceDB).addWater(dateKey: "2026-12-21", amountMl: 888, loggedAt: 5_000)
        // Leave WAL active (do NOT run DELETE checkpoint); restore directly from walSourcePath
        let targetPath = tmpDir.appendingPathComponent("restored-from-wal.sqlite").path
        let restored = try service.restoreSQLiteBackup(from: URL(fileURLWithPath: walSourcePath), replacing: targetPath)
        walSourceDB.close()
        defer { restored.close() }
        #expect(try WaterRepository(db: restored).dailyWaterTotalMl(dateKey: "2026-12-21") == 888)
    }
}
