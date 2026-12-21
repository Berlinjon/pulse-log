# PulseLog Phase 1 (Core Foundation) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and fully test the cross-platform pure Swift core of PulseLog (`CoreDomain`, `LocalDatabase`, `MoveKitCatalog`) on macOS Swift 6.3 CLT via `swift test`, ready for Phase 2 iOS SwiftUI + HealthKit integration once Xcode.app is installed.

**Architecture:** Three cleanly separated SwiftPM modules backed by Local-First standard SQLite (`GRDB.swift` v7, WAL mode, UUID primary keys, soft-delete tombstones, `sync_status`). `CoreDomain` holds zero-dependency domain entities, fitness/nutrition calculators, and sync/health/media protocols; `LocalDatabase` owns GRDB migrations, reactive repositories, and atomic backup/restore; `MoveKitCatalog` bundles CC BY 4.0 MoveKit 697 Chinese exercises, MIT `muscle-map` SVG path geometry, and a curated 150–200 Chinese/fitness food seed.

**Tech Stack:** Swift 6.1+ (SwiftPM, `swift test` with Swift Testing / XCTest), `GRDB.swift` (v7.x, MIT, FTS5 enabled), SQLite WAL, MoveKit Exercise Database (CC BY 4.0), MoveKit `muscle-map` (MIT), USDA CC0 / generic Chinese food seed JSON.

**Spec:** `docs/specs/2026-12-21-ios-health-app-design.md`

## Global Constraints

- Minimum platforms: iOS 17.0+, macOS 14.0+ (for CLI `swift test` execution on macOS 26.6.2 / Swift 6.3.3 CLT).
- Zero Apple CloudKit / SwiftData lock-in: all persistent state lives in standard relational SQLite via `GRDB.swift` (MIT).
- Every user-owned table includes `id TEXT PRIMARY KEY` (UUIDv4), `created_at INTEGER NOT NULL` (Unix ms), `updated_at INTEGER NOT NULL`, `deleted_at INTEGER NULL` (tombstone), and `sync_status TEXT NOT NULL DEFAULT 'pending'` (`pending` | `synced` | `conflict`).
- Canonical metric storage (`kg`, `cm`, `ml`, `kcal`); `user_profile.unit_system` reserved for V1.1 imperial support.
- Fixed daily calorie target: never add external exercise calories back into daily intake allowance; external HealthKit activities stay isolated in `external_activities`.
- Strict commercial licensing compliance: only CC BY 4.0 fields from `exercises.json` / `zh-CN.json` / `taxonomies.json` and MIT `muscle-map` paths ship in Release; `previews.movekit.com` watermarked URLs are stripped during Release import and `#if DEBUG`-gated in media providers.
- Keep `docs/superpowers/plans/2026-12-21-phase1-core-foundation.md` synced into the repo on Task 1.

## Review Focus

1. **FTS5 special characters in exercise search** (e.g., `"90/90"`, `"pull-up"`, `"foo\"bar"`, empty/whitespace queries): must never throw SQLite FTS5 syntax errors; safely sanitize/quote terms and return deterministic results (pinned in Task 3).
2. **Release-mode watermark media leakage**: `exercises.json` includes `poster`/`preview` URLs on `previews.movekit.com`; Release ingestion and `VectorAnatomyMediaProvider` must never persist or expose watermarked URLs (pinned in Task 5).
3. **Corrupt or incompatible `.sqlite` restore file**: attempting to restore a truncated, non-SQLite, or unknown-schema-version file must throw a typed error and leave the live database completely untouched and readable (pinned in Task 7).
4. **Deduplicated HealthKit upserts vs. multiple manual logs**: repeated upserts with the same `(source, external_id)` (including synthetic `("healthkit", "sleep-YYYY-MM-DD")`) must update in place without duplicates, while multiple manual rows with `external_id == NULL` on the same day must all persist independently (pinned in Task 2 & Task 4).
5. **Idempotent catalog re-seeding preserving user edits**: re-running MoveKit or Chinese food seeders on upgrade must update official rows without wiping user custom exercises/foods, `is_favorite` flags, or historical `meal_entries` nutrition snapshots (pinned in Task 4, Task 5 & Task 6).

---

## File Structure

```text
Package.swift
docs/superpowers/plans/2026-12-21-phase1-core-foundation.md
Sources/
├── CoreDomain/
│   ├── Models/
│   │   ├── CommonTypes.swift          # SyncStatus, MuscleGroup (16 cases), ExerciseTrackingType, DateKey
│   │   ├── Exercise.swift             # Exercise, WorkoutTemplate, WorkoutTemplateItem, WorkoutSession, WorkoutSet, SetType
│   │   ├── Nutrition.swift            # FoodItem, MealEntry, MealType, WaterLog
│   │   ├── HealthMetrics.swift        # BodyMetric, BodyMetricType, SleepLog, ExternalActivity
│   │   └── UserProfile.swift          # UserProfile, BiologicalSex, ActivityLevel, GoalType
│   ├── Calculators/
│   │   ├── WorkoutMetricsCalculator.swift   # Volume, Epley 1RM, mode-aware PRs
│   │   ├── MuscleHeatmapCalculator.swift    # 7-day working-set fatigue (primary 1.0, secondary 0.5, no warmups)
│   │   └── NutritionCalculator.swift        # Daily totals, Mifflin-St Jeor BMR/TDEE fixed target
│   └── Protocols/
│       └── ExtensionProtocols.swift         # SyncEngineProtocol, HealthDataSourceProtocol, ExerciseMediaProvider, EntitlementProvider, FoodLookupProvider
├── LocalDatabase/
│   ├── AppDatabase.swift              # DatabasePool/DatabaseQueue setup, WAL, FK, DatabaseMigrator v1_initial
│   ├── Records/
│   │   ├── ExerciseRecords.swift      # GRDB Codable/Fetchable/Persistable mappings for exercises & workouts
│   │   ├── NutritionRecords.swift     # GRDB mappings for food_items, meal_entries, water_logs
│   │   └── HealthRecords.swift        # GRDB mappings for body_metrics, sleep_logs, external_activities, user_profile
│   ├── Repositories/
│   │   ├── ExerciseRepository.swift   # Catalog batch upsert, custom exercise CRUD, safe FTS5 & facet search
│   │   ├── WorkoutRepository.swift    # Templates, sessions, last-set prefill, sets & volume recompute
│   │   ├── NutritionRepository.swift  # Foods, favorites, meal snapshot/quick-kcal logging, copy previous meal
│   │   ├── WaterRepository.swift      # 1-tap add, undo latest, daily total & history
│   │   ├── HealthMetricsRepository.swift # Weight/sleep manual + HealthKit UPSERT, external activities, 7-day MA
│   │   └── UserProfileRepository.swift   # Singleton profile with defaults (2000 kcal / 2000 ml / 450 min)
│   └── Backup/
│       └── BackupService.swift        # Atomic SQLite backup/restore with integrity+schema validation, JSON archive export
└── MoveKitCatalog/
    ├── Resources/
    │   ├── exercises.json             # Official MoveKit CC BY 4.0 catalog (697 exercises)
    │   ├── zh-CN.json                 # Official MoveKit CC BY 4.0 Simplified Chinese i18n
    │   ├── taxonomies.json            # Official MoveKit CC BY 4.0 taxonomies
    │   ├── foods_zh_cn.json           # Curated 150-200 Chinese & fitness basic foods (USDA CC0 + generic public values)
    │   ├── ATTRIBUTION.md             # CC BY 4.0 MoveKit & MIT muscle-map notices
    │   └── LICENSE-MUSCLE-MAP         # MIT license text from movekit-dev/muscle-map
    ├── MoveKitCatalogLoader.swift     # JSON decoding, tracking_type derivation, Release URL stripping, idempotent seeding
    ├── StarterTemplatesSeeder.swift   # 3 Chinese starter workout templates (全身入门 / 上下肢分化 / 推拉腿)
    ├── FoodCatalogSeeder.swift        # Idempotent Chinese food seeding preserving user favorites/custom foods
    ├── MediaProviders.swift           # VectorAnatomyMediaProvider, BundledPackMediaProvider, #if DEBUG preview provider
    └── MuscleMap/
        ├── SVGPathParser.swift        # Pure Swift SVG path command parser (M/L/C/Q/Z)
        └── MuscleMapGeometry.swift    # Front & back silhouettes + 16 MuscleGroup regions (viewBox 240x520)
Tests/
├── CoreDomainTests/
│   ├── WorkoutMetricsCalculatorTests.swift
│   ├── MuscleHeatmapCalculatorTests.swift
│   └── NutritionCalculatorTests.swift
├── LocalDatabaseTests/
│   ├── AppDatabaseMigrationTests.swift
│   ├── ExerciseAndWorkoutRepositoryTests.swift
│   ├── NutritionAndWaterRepositoryTests.swift
│   ├── HealthMetricsAndProfileRepositoryTests.swift
│   └── BackupServiceTests.swift
└── MoveKitCatalogTests/
    ├── MoveKitCatalogLoaderTests.swift
    ├── MuscleMapGeometryTests.swift
    ├── FoodCatalogSeederTests.swift
    └── EndToEndDayFlowTests.swift
```

---

### Task 1: SwiftPM Workspace & `CoreDomain` Models, Protocols, and Calculators

**Files:**
- Create: `Package.swift`
- Create: `docs/superpowers/plans/2026-12-21-phase1-core-foundation.md` (copy of approved plan)
- Create: `Sources/CoreDomain/Models/CommonTypes.swift`
- Create: `Sources/CoreDomain/Models/Exercise.swift`
- Create: `Sources/CoreDomain/Models/Nutrition.swift`
- Create: `Sources/CoreDomain/Models/HealthMetrics.swift`
- Create: `Sources/CoreDomain/Models/UserProfile.swift`
- Create: `Sources/CoreDomain/Calculators/WorkoutMetricsCalculator.swift`
- Create: `Sources/CoreDomain/Calculators/MuscleHeatmapCalculator.swift`
- Create: `Sources/CoreDomain/Calculators/NutritionCalculator.swift`
- Create: `Sources/CoreDomain/Protocols/ExtensionProtocols.swift`
- Test: `Tests/CoreDomainTests/WorkoutMetricsCalculatorTests.swift`
- Test: `Tests/CoreDomainTests/MuscleHeatmapCalculatorTests.swift`
- Test: `Tests/CoreDomainTests/NutritionCalculatorTests.swift`

**Interfaces:**
- Consumes: Foundation only (zero third-party dependencies in `CoreDomain`).
- Produces:
  - `MuscleGroup: String, CaseIterable, Codable, Sendable` (exact 16 MoveKit canonical names: `chest`, `back`, `lowerBack`, `trapezius`, `shoulders`, `biceps`, `triceps`, `forearms`, `core`, `glutes`, `quadriceps`, `hamstrings`, `adductors`, `calves`, `tibialis`, `neck` with `canonicalName: String` and `zhName: String`)
  - `ExerciseTrackingType: String, Codable, Sendable` (`weightedReps`, `bodyweightReps`, `duration`, `cardio`)
  - `SyncStatus: String, Codable, Sendable` (`pending`, `synced`, `conflict`)
  - `SetType: String, Codable, Sendable` (`warmup`, `working`, `drop`, `failure`)
  - `MealType: String, Codable, Sendable` (`breakfast`, `lunch`, `dinner`, `snack`)
  - `BodyMetricType: String, Codable, Sendable` (`weightKg`, `bodyFatPercent`)
  - `DateKey` helper: `DateKey.from(_ date: Date, timeZone: TimeZone = .current) -> String` (`YYYY-MM-DD`)
  - Domain structs (`Sendable`, `Equatable`, `Codable`, `Identifiable`): `Exercise`, `WorkoutTemplate`, `WorkoutTemplateItem`, `WorkoutSession`, `WorkoutSet`, `FoodItem`, `MealEntry`, `WaterLog`, `BodyMetric`, `SleepLog`, `ExternalActivity`, `UserProfile`
  - `WorkoutMetricsCalculator.sessionVolumeKg(sets: [WorkoutSet]) -> Double`
  - `WorkoutMetricsCalculator.estimated1RM(weightKg: Double, reps: Int) -> Double`
  - `WorkoutMetricsCalculator.personalRecord(for exercise: Exercise, completedSets: [WorkoutSet]) -> ExercisePR?`
  - `MuscleHeatmapCalculator.compute7DayScores(sets: [(WorkoutSet, Exercise)]) -> [MuscleGroup: MuscleHeatScore]`
  - `NutritionCalculator.dailySummary(entries: [MealEntry], waterLogs: [WaterLog], profile: UserProfile) -> DailyNutritionSummary`
  - `NutritionCalculator.recommendedTargets(sex: BiologicalSex, age: Int, heightCm: Double, weightKg: Double, activity: ActivityLevel, goal: GoalType) -> NutritionTargets`
  - Protocols: `SyncEngineProtocol`, `HealthDataSourceProtocol`, `ExerciseMediaProvider`, `EntitlementProvider`, `FoodLookupProvider`

- [ ] **Step 1: Initialize `Package.swift` and copy approved plan to `docs/superpowers/plans/`**

Create `Package.swift` with `// swift-tools-version: 6.1`, platforms `[.iOS(.v17), .macOS(.v14)]`, dependency `.package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")`, libraries and targets for `CoreDomain`, `LocalDatabase` (depends on `CoreDomain` + `GRDB`), `MoveKitCatalog` (depends on `CoreDomain` + `LocalDatabase`, `resources: [.process("Resources")]`), and corresponding test targets. Add placeholder empty files for `LocalDatabase` and `MoveKitCatalog` only if needed for SPM resolution.

- [ ] **Step 2: Write failing tests for `CoreDomain` calculators**

In `Tests/CoreDomainTests/`:
- `WorkoutMetricsCalculatorTests`:
  - `testSessionVolumeExcludesIncompleteAndWarmupSets()`: weighted completed working/drop sets sum `weightKg * Double(reps)`; incomplete sets and `warmup` sets contribute `0`.
  - `testEpley1RM()`: `100 kg × 1 rep == 100.0`, `100 kg × 10 reps == 133.33...`, `0 reps` returns `0`.
  - `testPersonalRecordByTrackingType()`: `weightedReps` picks max Epley 1RM; `bodyweightReps` picks max added weight then max reps (does not fail on `0 kg`); `duration` picks max `durationSec`; `cardio` picks max `distanceM` or `durationSec`.
- `MuscleHeatmapCalculatorTests`:
  - `testSevenDayScoreWeightsPrimaryAndSecondaryAndIgnoresWarmups()`: 2 completed working sets of Chest (primary) + Triceps/Shoulders (secondary) + 1 warmup set → Chest score `2.0`, Triceps `1.0`, Shoulders `1.0`, heat levels mapped deterministically (`0`: 0, `1`: >0..<3, `2`: 3..<6, `3`: 6..<10, `4`: >=10).
- `NutritionCalculatorTests`:
  - `testMifflinStJeorTargets()`: male 30y 175cm 75kg moderate maintain ≈ `2655 kcal` (`BMR = 10*75 + 6.25*175 - 5*30 + 5 = 1698.75`, `× 1.55 ≈ 2633`); cut subtracts `400 kcal` (floor `1200`), bulk adds `250 kcal`.
  - `testDailySummaryUsesFixedTargetWithoutExerciseEatBack()`: passing entries totaling `1450 kcal` against `2000 kcal` target reports `remainingKcal == 550` regardless of any external workout.

- [ ] **Step 3: Run `swift test --filter CoreDomainTests` to verify failure**

Run: `swift test --filter CoreDomainTests`
Expected: FAIL (missing `CoreDomain` types and calculators).

- [ ] **Step 4: Implement `CoreDomain` models, protocols, and calculators**

Implement all files under `Sources/CoreDomain/` matching exact signatures in **Interfaces** and spec constants (`UserProfile.default`: `dailyKcalTarget = 2000`, `proteinTargetG = 150`, `carbsTargetG = 200`, `fatTargetG = 65`, `dailyWaterMlTarget = 2000`, `dailySleepMinTarget = 450`, `defaultRestSec = 90`, `unitSystem = "metric"`).

- [ ] **Step 5: Run `swift test --filter CoreDomainTests` to verify pass**

Run: `swift test --filter CoreDomainTests`
Expected: PASS (all `CoreDomainTests` green).

- [ ] **Step 6: Commit**

```bash
git add Package.swift docs/superpowers/plans/2026-12-21-phase1-core-foundation.md Sources/CoreDomain Tests/CoreDomainTests
git commit -m "feat(core): add SwiftPM workspace and CoreDomain models, protocols, and calculators"
```

---

### Task 2: `LocalDatabase` GRDB Engine, Versioned SQLite Migrations, & Sync-Ready Record Layer

**Files:**
- Create: `Sources/LocalDatabase/AppDatabase.swift`
- Create: `Sources/LocalDatabase/Records/ExerciseRecords.swift`
- Create: `Sources/LocalDatabase/Records/NutritionRecords.swift`
- Create: `Sources/LocalDatabase/Records/HealthRecords.swift`
- Test: `Tests/LocalDatabaseTests/AppDatabaseMigrationTests.swift`

**Interfaces:**
- Consumes: `CoreDomain` models and enums; `GRDB` (`DatabasePool`, `DatabaseQueue`, `DatabaseMigrator`, `DatabaseWriter`).
- Produces:
  - `AppDatabase` (`public final class AppDatabase: @unchecked Sendable`):
    - `public static func open(atPath path: String) throws -> AppDatabase` (WAL + `PRAGMA foreign_keys = ON`)
    - `public static func makeInMemory() throws -> AppDatabase`
    - `public var writer: any DatabaseWriter { get }`
    - `public var databasePath: String? { get }`
    - `public static let currentSchemaVersion = "v1_initial"`
  - Record types conforming to `Codable, FetchableRecord, PersistableRecord` with domain round-trip `init(domain:)` / `toDomain()` for all 11 tables.

- [ ] **Step 1: Write failing tests for schema migration, constraints, and FTS5 triggers**

In `Tests/LocalDatabaseTests/AppDatabaseMigrationTests.swift`:
- `testMigrationCreatesAllTablesAndWALOnDisk()`: opens disk DB in temp dir, verifies `PRAGMA journal_mode` == `"wal"`, `PRAGMA foreign_keys` == `1`, and all 12 objects (`user_profile`, `exercises`, `exercises_fts`, `workout_templates`, `workout_template_items`, `workout_sessions`, `workout_sets`, `food_items`, `meal_entries`, `water_logs`, `body_metrics`, `sleep_logs`, `external_activities`, `catalog_meta`) exist.
- `testPartialUniqueIndexAllowsMultipleManualNullExternalIdsButDeduplicatesHealthKit()`: inserts two manual `body_metrics` rows with `external_id = nil` on same `date_key` (both succeed), then inserts a second row with duplicate `("healthkit", "hk-uuid-1")` and verifies uniqueness constraint violation.
- `testExercisesFTS5TriggersStaySyncedOnInsertAndUpdate()`: inserts an `exercises` row with Chinese name + aliases and queries `exercises_fts MATCH ?`, asserting rowid matches.

- [ ] **Step 2: Run `swift test --filter AppDatabaseMigrationTests` to verify failure**

Run: `swift test --filter AppDatabaseMigrationTests`
Expected: FAIL (`AppDatabase` not defined).

- [ ] **Step 3: Implement `AppDatabase.swift` and GRDB Record mappings**

Define `DatabaseMigrator` `v1_initial` creating all tables from spec Section 5 plus `catalog_meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)`, indexes on `date_key`, `deleted_at`, `sync_status`, partial unique indexes `UNIQUE (source, external_id) WHERE external_id IS NOT NULL` on `body_metrics`, `sleep_logs`, and `external_activities`, and `exercises_fts` (`USING fts5(name_zh, name_en, aliases_text, content='exercises', content_rowid='rowid')` with insert/update/delete triggers).

- [ ] **Step 4: Run `swift test --filter AppDatabaseMigrationTests` to verify pass**

Run: `swift test --filter AppDatabaseMigrationTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/LocalDatabase Tests/LocalDatabaseTests/AppDatabaseMigrationTests.swift
git commit -m "feat(db): add GRDB AppDatabase, v1 SQLite schema migrations, FTS5, and records"
```

---

### Task 3: Exercise & Workout Repositories (`ExerciseRepository`, `WorkoutRepository`)

**Files:**
- Create: `Sources/LocalDatabase/Repositories/ExerciseRepository.swift`
- Create: `Sources/LocalDatabase/Repositories/WorkoutRepository.swift`
- Test: `Tests/LocalDatabaseTests/ExerciseAndWorkoutRepositoryTests.swift`

**Interfaces:**
- Consumes: `AppDatabase`, `ExerciseRecords`, `CoreDomain` (`Exercise`, `WorkoutTemplate`, `WorkoutSession`, `WorkoutSet`, `WorkoutMetricsCalculator`, `MuscleHeatmapCalculator`).
- Produces:
  - `ExerciseRepository`:
    - `public func upsertCatalogExercises(_ exercises: [Exercise]) throws`
    - `public func createCustomExercise(_ exercise: Exercise) throws -> Exercise`
    - `public func fetchBySlug(_ slug: String) throws -> Exercise?`
    - `public func search(query: String?, muscle: MuscleGroup?, equipment: String?, difficulty: String?, limit: Int = 100) throws -> [Exercise]`
    - `public func observeAll() -> ValueObservation<ValueReducers.Fetch<[Exercise]>>`
  - `WorkoutRepository`:
    - `public func saveTemplate(_ template: WorkoutTemplate, items: [WorkoutTemplateItem]) throws`
    - `public func fetchTemplates() throws -> [(WorkoutTemplate, [WorkoutTemplateItem])]`
    - `public func startSession(title: String, templateId: String?, startedAt: Int64) throws -> WorkoutSession`
    - `public func addOrUpdateSet(_ set: WorkoutSet) throws -> WorkoutSet`
    - `public func softDeleteSet(id: String, at: Int64) throws`
    - `public func completeSession(id: String, endedAt: Int64, notes: String?) throws -> WorkoutSession`
    - `public func fetchLastPerformedSets(forExerciseId exerciseId: String, excludingSessionId: String?) throws -> [WorkoutSet]`
    - `public func fetchCompletedSets(sinceMs: Int64) throws -> [(WorkoutSet, Exercise)]`
    - `public func fetchSessions(fromMs: Int64, toMs: Int64) throws -> [WorkoutSession]`

- [ ] **Step 1: Write failing tests for `ExerciseRepository` & `WorkoutRepository`**

In `Tests/LocalDatabaseTests/ExerciseAndWorkoutRepositoryTests.swift`:
- `testFTSSearchHandlesChineseEnglishAliasesAndSpecialCharacters()` (**Review Focus #1**): searches `"高脚杯"`, `"Goblet"`, `"90/90"`, `"pull-up"`, `"foo\"bar"`, and `"   "` — asserts expected matches and zero SQLite syntax errors.
- `testFilterByMuscleAndEquipmentCombinations()`: filters by `MuscleGroup.chest` + `"Dumbbell"` returns only matching exercises.
- `testStartSessionLogSetsRecomputeVolumeAndPrefillLastSets()`: creates template → starts session 1 → logs 1 warmup + 2 working sets (`80kg×8`, `80kg×10`) → completes session → asserts `totalVolumeKg == 1440` and `syncStatus == .pending` → starts session 2 → `fetchLastPerformedSets` returns the 2 working sets from session 1 and ignores soft-deleted sets.
- `testSoftDeleteSetPreservesTombstoneAndRecalculatesVolume()`: soft-deletes a set, verifies row still exists in SQLite with `deleted_at != nil`, `sync_status == "pending"`, and session volume updates cleanly.

- [ ] **Step 2: Run `swift test --filter ExerciseAndWorkoutRepositoryTests` to verify failure**

Run: `swift test --filter ExerciseAndWorkoutRepositoryTests`
Expected: FAIL.

- [ ] **Step 3: Implement `ExerciseRepository.swift` and `WorkoutRepository.swift`**

In `ExerciseRepository.search`, sanitize user input for FTS5 by splitting whitespace tokens, stripping quotes/control chars, wrapping each token as `"\"\(escaped)\"*"`, and falling back to safe `LIKE` filtering for CJK substring queries (since SQLite default `unicode61` tokenizer does not segment Chinese characters without spaces — **critical for Chinese search UX!**). Ensure `WorkoutRepository` recomputes `total_volume_kg` using `WorkoutMetricsCalculator.sessionVolumeKg` inside the same write transaction.

- [ ] **Step 4: Run `swift test --filter ExerciseAndWorkoutRepositoryTests` to verify pass**

Run: `swift test --filter ExerciseAndWorkoutRepositoryTests`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/LocalDatabase/Repositories/ExerciseRepository.swift Sources/LocalDatabase/Repositories/WorkoutRepository.swift Tests/LocalDatabaseTests/ExerciseAndWorkoutRepositoryTests.swift
git commit -m "feat(db): implement ExerciseRepository with safe CJK/FTS5 search and WorkoutRepository"
```

---

### Task 4: Nutrition, Water, Health Metrics, & UserProfile Repositories

**Files:**
- Create: `Sources/LocalDatabase/Repositories/NutritionRepository.swift`
- Create: `Sources/LocalDatabase/Repositories/WaterRepository.swift`
- Create: `Sources/LocalDatabase/Repositories/HealthMetricsRepository.swift`
- Create: `Sources/LocalDatabase/Repositories/UserProfileRepository.swift`
- Test: `Tests/LocalDatabaseTests/NutritionAndWaterRepositoryTests.swift`
- Test: `Tests/LocalDatabaseTests/HealthMetricsAndProfileRepositoryTests.swift`

**Interfaces:**
- Consumes: `AppDatabase`, `NutritionRecords`, `HealthRecords`, `CoreDomain`.
- Produces:
  - `NutritionRepository`:
    - `public func upsertSeedFoods(_ foods: [FoodItem]) throws` (preserves existing `is_favorite` and never touches `is_custom = 1`)
    - `public func saveCustomFood(_ food: FoodItem) throws -> FoodItem`
    - `public func setFavorite(foodId: String, isFavorite: Bool) throws`
    - `public func searchFoods(query: String?, favoritesOnly: Bool, limit: Int = 50) throws -> [FoodItem]`
    - `public func addMealEntry(_ entry: MealEntry) throws -> MealEntry` (supports both food-backed snapshot and quick-kcal `foodItemId == nil`)
    - `public func copyMealGroup(fromDateKey: String, mealType: MealType, toDateKey: String, nowMs: Int64) throws -> [MealEntry]`
    - `public func softDeleteMealEntry(id: String, at: Int64) throws`
    - `public func fetchMealEntries(dateKey: String) throws -> [MealEntry]`
  - `WaterRepository`:
    - `public func addWater(dateKey: String, amountMl: Int, loggedAt: Int64) throws -> WaterLog`
    - `public func undoLatestWater(dateKey: String, at: Int64) throws -> WaterLog?`
    - `public func fetchWaterLogs(dateKey: String) throws -> [WaterLog]`
    - `public func dailyWaterTotalMl(dateKey: String) throws -> Int`
  - `HealthMetricsRepository`:
    - `public func logManualBodyMetric(_ metric: BodyMetric) throws -> BodyMetric`
    - `public func upsertExternalBodyMetric(_ metric: BodyMetric) throws` (requires non-nil `externalId`)
    - `public func upsertSleepLog(_ log: SleepLog) throws` (upserts by `(source, external_id)` when `externalId != nil`, e.g. `("healthkit", "sleep-\(dateKey)")`)
    - `public func upsertExternalActivity(_ activity: ExternalActivity) throws`
    - `public func fetchWeightTrend(fromDateKey: String, toDateKey: String) throws -> [WeightTrendPoint]` (includes 7-day moving average)
    - `public func fetchSleepLogs(fromDateKey: String, toDateKey: String) throws -> [SleepLog]`
    - `public func fetchExternalActivities(dateKey: String) throws -> [ExternalActivity]`
  - `UserProfileRepository`:
    - `public func fetchOrCreateDefault() throws -> UserProfile`
    - `public func update(_ profile: UserProfile) throws`

- [ ] **Step 1: Write failing tests for Nutrition, Water, HealthMetrics, and UserProfile repositories**

In `Tests/LocalDatabaseTests/NutritionAndWaterRepositoryTests.swift`:
- `testMealSnapshotRemainsImmutableAfterEditingCustomFood()` (**Review Focus #5**): creates custom food → logs meal entry → updates food's `kcalPer100g` → asserts historical `meal_entries` row retains original `foodNameSnapshot` and `kcal`.
- `testQuickCalorieEntryWithNilFoodItemId()`: logs `"外卖盖饭"` 650 kcal with `foodItemId == nil` and verifies daily summary includes it.
- `testCopyPreviousMealGroupClonesWithFreshUUIDs()`: copies yesterday's breakfast (2 items) to today → verifies 2 new rows with distinct UUIDs, `dateKey == today`, `syncStatus == .pending`, original rows untouched.
- `testOneTapWaterAndUndoLatest()`: adds `+250ml`, `+500ml` → total `750ml` → calls `undoLatestWater` → soft-deletes only the `500ml` entry, leaving total `250ml`.

In `Tests/LocalDatabaseTests/HealthMetricsAndProfileRepositoryTests.swift`:
- `testHealthKitSleepAndWeightUpsertDeduplication()` (**Review Focus #4**): upserts `("healthkit", "sleep-2026-12-21")` twice with updated `totalMinutes` (420 → 465) → asserts row count == 1 and value == 465; logs two manual weight entries on same day (`externalId == nil`) → asserts both persist.
- `testExternalActivityRemainsIsolatedFromWorkoutSessions()`: upserts an Apple Watch run into `external_activities` and verifies `workout_sessions` remains empty.
- `testWeightTrendComputesSevenDayMovingAverage()` and `testUserProfileReturnsSpecDefaults()`.

- [ ] **Step 2: Run `swift test --filter "NutritionAndWaterRepositoryTests|HealthMetricsAndProfileRepositoryTests"` to verify failure**

Run: `swift test --filter "NutritionAndWaterRepositoryTests|HealthMetricsAndProfileRepositoryTests"`
Expected: FAIL.

- [ ] **Step 3: Implement all 4 repositories**

Implement `NutritionRepository`, `WaterRepository`, `HealthMetricsRepository`, and `UserProfileRepository` with strict `deleted_at IS NULL` query filtering and `updated_at` / `sync_status = 'pending'` updates on mutations.

- [ ] **Step 4: Run tests to verify pass**

Run: `swift test --filter "NutritionAndWaterRepositoryTests|HealthMetricsAndProfileRepositoryTests"`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/LocalDatabase/Repositories Tests/LocalDatabaseTests
git commit -m "feat(db): implement Nutrition, Water, HealthMetrics, and UserProfile repositories"
```

---

### Task 5: `MoveKitCatalog` 697 Chinese Exercise Pipeline, Starter Templates, & Release-Safe Media Policy

**Files:**
- Create: `Sources/MoveKitCatalog/Resources/exercises.json` (downloaded from `movekit-dev/exercise-database@main`, CC BY 4.0)
- Create: `Sources/MoveKitCatalog/Resources/zh-CN.json` (downloaded from `movekit-dev/exercise-database@main`, CC BY 4.0)
- Create: `Sources/MoveKitCatalog/Resources/taxonomies.json` (downloaded from `movekit-dev/exercise-database@main`, CC BY 4.0)
- Create: `Sources/MoveKitCatalog/Resources/ATTRIBUTION.md`
- Create: `Sources/MoveKitCatalog/MoveKitCatalogLoader.swift`
- Create: `Sources/MoveKitCatalog/StarterTemplatesSeeder.swift`
- Create: `Sources/MoveKitCatalog/MediaProviders.swift`
- Test: `Tests/MoveKitCatalogTests/MoveKitCatalogLoaderTests.swift`

**Interfaces:**
- Consumes: `CoreDomain` (`Exercise`, `MuscleGroup`, `ExerciseTrackingType`, `ExerciseMediaProvider`, `WorkoutTemplate`), `LocalDatabase` (`AppDatabase`, `ExerciseRepository`, `WorkoutRepository`).
- Produces:
  - `MoveKitCatalogLoader`:
    - `public static let catalogVersion = "movekit-2026-12-v1"`
    - `public func loadBundledExercises() throws -> [Exercise]`
    - `public func seedIfNeeded(into db: AppDatabase) throws -> Int` (idempotent via `catalog_meta`, never overwrites `is_custom = 1`)
    - `public static func inferTrackingType(equipment: [String], movementPatterns: [String]) -> ExerciseTrackingType`
  - `StarterTemplatesSeeder`:
    - `public func seedStarterTemplatesIfNeeded(into db: AppDatabase) throws` (3 Chinese starter templates: `全身入门`, `上下肢分化`, `推拉腿` referencing verified MoveKit slugs)
  - `VectorAnatomyMediaProvider: ExerciseMediaProvider` (Release default — returns `.vectorAnatomyOnly`)
  - `BundledPackMediaProvider: ExerciseMediaProvider` (resolves local clean MP4 from optional paid pack directory, falls back to `.vectorAnatomyOnly`)
  - `#if DEBUG` `DebugPreviewMediaProvider: ExerciseMediaProvider` (only compiled in Debug builds)

- [ ] **Step 1: Fetch official MoveKit CC BY 4.0 data files into `Sources/MoveKitCatalog/Resources/`**

Download `exercises.json`, `zh-CN.json`, `taxonomies.json` directly from `https://raw.githubusercontent.com/movekit-dev/exercise-database/main/data/` and create `ATTRIBUTION.md` containing the verbatim required notice: `Exercise data by MoveKit (https://movekit.com), licensed under CC BY 4.0.`

- [ ] **Step 2: Write failing tests for MoveKit ingestion, licensing compliance, and starter templates**

In `Tests/MoveKitCatalogTests/MoveKitCatalogLoaderTests.swift`:
- `testBundledCatalogLoadsAll697ExercisesWithChineseNamesAndDescriptions()`: loads bundled JSON → asserts `count == 697`, every exercise has non-empty `nameZh`, `nameEn`, `descriptionZh`, and at least 1 valid `MuscleGroup`.
- `testReleaseMediaPolicyNeverExposesWatermarkPreviewURLs()` (**Review Focus #2**): verifies `VectorAnatomyMediaProvider.media(for:)` returns `.vectorAnatomyOnly` for every exercise and no persisted SQLite column stores `previews.movekit.com`.
- `testTrackingTypeInferenceCoversAllFourModes()`: asserts Barbell Bench Press → `.weightedReps`, Bodyweight Push-up → `.bodyweightReps`, Stretch/Plank → `.duration`, Cardio/Bicycle → `.cardio`.
- `testIdempotentReseedPreservesCustomExercises()` (**Review Focus #5**): seeds catalog → creates a user custom exercise → re-runs `seedIfNeeded` (including forced version bump) → asserts 697 official + 1 custom = 698 exercises intact.
- `testStarterTemplatesReferenceValidMoveKitExercises()`: seeds 3 Chinese starter templates and verifies every `WorkoutTemplateItem.exerciseId` resolves to an existing MoveKit exercise.

- [ ] **Step 3: Run `swift test --filter MoveKitCatalogLoaderTests` to verify failure**

Run: `swift test --filter MoveKitCatalogLoaderTests`
Expected: FAIL.

- [ ] **Step 4: Implement `MoveKitCatalogLoader.swift`, `StarterTemplatesSeeder.swift`, and `MediaProviders.swift`**

Parse `exercises.json` + `zh-CN.json` cleanly, strip `poster`/`preview` fields during decoding (never decoded into `Exercise` domain model), infer `trackingType` deterministically, and implement idempotent seeding + 3 verified starter templates.

- [ ] **Step 5: Run `swift test --filter MoveKitCatalogLoaderTests` to verify pass**

Run: `swift test --filter MoveKitCatalogLoaderTests`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add Sources/MoveKitCatalog Tests/MoveKitCatalogTests/MoveKitCatalogLoaderTests.swift
git commit -m "feat(catalog): bundle MoveKit 697 Chinese exercises, starter templates, and release-safe media providers"
```

---

### Task 6: MIT Native Vector Muscle Map (`SVGPathParser` + `MuscleMapGeometry`) & 150+ Chinese Food Seed

**Files:**
- Create: `Sources/MoveKitCatalog/Resources/LICENSE-MUSCLE-MAP` (MIT license from `movekit-dev/muscle-map`)
- Create: `Sources/MoveKitCatalog/Resources/muscle_map_paths.json` (extracted front/back silhouette & 16-muscle SVG path strings from MIT `movekit-dev/muscle-map/src/paths.ts`, viewBox `0 0 240 520`)
- Create: `Sources/MoveKitCatalog/Resources/foods_zh_cn.json` (curated 160+ common Chinese & fitness foods from USDA CC0 + public generic nutrition data)
- Create: `Sources/MoveKitCatalog/MuscleMap/SVGPathParser.swift`
- Create: `Sources/MoveKitCatalog/MuscleMap/MuscleMapGeometry.swift`
- Create: `Sources/MoveKitCatalog/FoodCatalogSeeder.swift`
- Test: `Tests/MoveKitCatalogTests/MuscleMapGeometryTests.swift`
- Test: `Tests/MoveKitCatalogTests/FoodCatalogSeederTests.swift`

**Interfaces:**
- Consumes: `CoreDomain` (`MuscleGroup`, `FoodItem`), `LocalDatabase` (`AppDatabase`, `NutritionRepository`).
- Produces:
  - `SVGPathCommand: Equatable, Sendable` (`.moveTo(x: Double, y: Double)`, `.lineTo(x: Double, y: Double)`, `.cubicCurveTo(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)`, `.quadCurveTo(cx: Double, cy: Double, x: Double, y: Double)`, `.close`)
  - `SVGPathParser.parse(_ d: String) throws -> [SVGPathCommand]`
  - `BodySide: String, Codable, Sendable` (`front`, `back`)
  - `MuscleMapGeometry`:
    - `public static let viewBoxSize = (width: 240.0, height: 520.0)`
    - `public static func loadBundled() throws -> MuscleMapGeometry`
    - `public func silhouette(for side: BodySide) -> BodySilhouettePaths`
    - `public func paths(for muscle: MuscleGroup, side: BodySide) -> [[SVGPathCommand]]`
    - `public var coveredMuscles: Set<MuscleGroup> { get }`
  - `FoodCatalogSeeder`:
    - `public static let seedVersion = "foods-zh-cn-v1"`
    - `public func seedIfNeeded(into db: AppDatabase) throws -> Int`

- [ ] **Step 1: Fetch MIT `muscle-map` paths & license and author curated `foods_zh_cn.json`**

Fetch `LICENSE` and `src/paths.ts` from `movekit-dev/muscle-map`, extract the exact `front`/`back` silhouette + 16 muscle SVG path strings into `muscle_map_paths.json`, update `ATTRIBUTION.md`, and create `foods_zh_cn.json` with 160+ verified common Chinese & fitness foods across categories (`主食`, `肉蛋奶`, `豆制品`, `蔬菜`, `水果`, `坚果油脂`, `饮品补剂`, `常见餐食`), each with `name`, `category`, `kcalPer100g`, `proteinG`, `carbsG`, `fatG`, `defaultServingLabel`, `defaultServingG`.

- [ ] **Step 2: Write failing tests for `SVGPathParser`, `MuscleMapGeometry`, and `FoodCatalogSeeder`**

In `Tests/MoveKitCatalogTests/MuscleMapGeometryTests.swift`:
- `testAll16MusclesAndBothSilhouettesParseCleanlyWithinViewBox()`: loads `MuscleMapGeometry`, verifies `coveredMuscles == Set(MuscleGroup.allCases)` (all 16 muscles present across front/back), every path parses with `> 0` commands, and every coordinate lies within `[-5, 245] × [-5, 525]`.
- `testSVGPathParserHandlesRelativeAndChainedCommands()`: unit tests `M/m`, `L/l`, `H/h`, `V/v`, `C/c`, `Q/q`, `Z/z` and negative compact numbers like `"10-20"`.

In `Tests/MoveKitCatalogTests/FoodCatalogSeederTests.swift`:
- `testFoodSeedImportsAtLeast150ValidChineseFoods()`: seeds DB, verifies `count >= 150`, all macros `>= 0`, `defaultServingG > 0`, and searching `"鸡胸肉"` / `"米饭"` / `"鸡蛋"` returns expected hits.
- `testFoodReseedPreservesFavoritesAndCustomFoods()` (**Review Focus #5**): marks `"鸡胸肉"` as favorite, adds custom food `"自制燕麦碗"`, re-runs seeder → asserts favorite flag and custom food both remain intact.

- [ ] **Step 3: Run `swift test --filter "MuscleMapGeometryTests|FoodCatalogSeederTests"` to verify failure**

Run: `swift test --filter "MuscleMapGeometryTests|FoodCatalogSeederTests"`
Expected: FAIL.

- [ ] **Step 4: Implement `SVGPathParser.swift`, `MuscleMapGeometry.swift`, and `FoodCatalogSeeder.swift`**

Implement full pure Swift SVG path tokenizer/parser and idempotent food catalog seeder.

- [ ] **Step 5: Run tests to verify pass**

Run: `swift test --filter "MuscleMapGeometryTests|FoodCatalogSeederTests"`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add Sources/MoveKitCatalog Tests/MoveKitCatalogTests
git commit -m "feat(catalog): add MIT native muscle-map vector geometry and 160+ Chinese food seed"
```

---

### Task 7: Atomic `.sqlite` Backup/Restore, `.json` Archive Export, & End-to-End Verification

**Files:**
- Create: `Sources/LocalDatabase/Backup/BackupService.swift`
- Test: `Tests/LocalDatabaseTests/BackupServiceTests.swift`
- Test: `Tests/MoveKitCatalogTests/EndToEndDayFlowTests.swift`

**Interfaces:**
- Consumes: `AppDatabase`, all Repositories, `MoveKitCatalogLoader`, `FoodCatalogSeeder`, `StarterTemplatesSeeder`, `CoreDomain` calculators.
- Produces:
  - `BackupError: Error, Equatable` (`invalidSQLiteFile`, `integrityCheckFailed`, `incompatibleSchemaVersion(found: String?, expected: String)`, `inMemoryDatabaseUnsupported`)
  - `BackupService`:
    - `public func exportSQLiteBackup(from db: AppDatabase, to destinationURL: URL) throws` (uses GRDB online `backup(to:)` API — WAL safe)
    - `public func validateSQLiteBackup(at sourceURL: URL) throws` (`PRAGMA quick_check` / `integrity_check` + checks `grdb_migrations` contains `AppDatabase.currentSchemaVersion` and no unknown future migrations)
    - `public func restoreSQLiteBackup(from sourceURL: URL, replacing dbPath: String) throws -> AppDatabase` (validates source first, stages copy, atomically replaces live file and clears stale `-wal`/`-shm`, reopens fresh `AppDatabase`)
    - `public func exportJSONArchive(from db: AppDatabase, exportedAt: Date = Date()) throws -> Data` (versioned JSON snapshot of user tables: `user_profile`, custom `exercises`, `workout_templates`, `workout_template_items`, `workout_sessions`, `workout_sets`, custom/favorited `food_items`, `meal_entries`, `water_logs`, `body_metrics`, `sleep_logs`, `external_activities`)

- [ ] **Step 1: Write failing tests for `BackupService` and end-to-end day flow**

In `Tests/LocalDatabaseTests/BackupServiceTests.swift`:
- `testExportAndAtomicRestoreRecoversExactDatabaseState()`: populates DB → exports `.sqlite` → mutates/deletes records in live DB → restores backup → verifies original records return intact.
- `testRestoreRejectsCorruptOrIncompatibleFileWithoutTouchingLiveDB()` (**Review Focus #3**): feeds (a) plain text file and (b) SQLite DB missing `v1_initial` migration → asserts `BackupError` thrown and live DB remains readable with all existing rows intact.
- `testExportJSONArchiveContainsUserDataWithoutStatic697CatalogBloat()`: verifies JSON decodes cleanly with schema version and user records while excluding `is_custom == 0` MoveKit catalog rows.

In `Tests/MoveKitCatalogTests/EndToEndDayFlowTests.swift`:
- `testFullDayHealthFlowEndToEnd()`: on a real disk temp SQLite DB:
  1. Initializes `AppDatabase` + seeds 697 MoveKit exercises + 3 starter templates + 160+ Chinese foods + loads 16-muscle vector geometry;
  2. Calculates Mifflin-St Jeor targets and saves `UserProfile`;
  3. Starts `"推拉腿"` session, logs working & warmup sets, completes session, computes 7-day muscle heatmap;
  4. Logs 2 meals (1 from Chinese food seed + 1 quick calorie entry), copies breakfast to next day, logs 3 water entries and undoes 1;
  5. Upserts HealthKit weight, deduplicated cross-midnight sleep (`sleep-2026-12-21`), and an Apple Watch external run (confirming fixed daily calorie target & strength volume remain unaffected);
  6. Exports SQLite backup + JSON archive, mutates live DB, restores SQLite backup, and asserts complete parity.

- [ ] **Step 2: Run `swift test --filter "BackupServiceTests|EndToEndDayFlowTests"` to verify failure**

Run: `swift test --filter "BackupServiceTests|EndToEndDayFlowTests"`
Expected: FAIL.

- [ ] **Step 3: Implement `BackupService.swift`**

Implement WAL-safe GRDB `backup(to:)`, strict integrity + `grdb_migrations` validation before touching live files, atomic replacement with `-wal`/`-shm` cleanup, and `JSONEncoder` ISO-8601 archive export.

- [ ] **Step 4: Run full test suite (`swift test`)**

Run: `swift test`
Expected: PASS — every test across `CoreDomainTests`, `LocalDatabaseTests`, and `MoveKitCatalogTests` passes with 0 errors and 0 warnings in our targets.

- [ ] **Step 5: Commit**

```bash
git add Sources/LocalDatabase/Backup/BackupService.swift Tests/LocalDatabaseTests/BackupServiceTests.swift Tests/MoveKitCatalogTests/EndToEndDayFlowTests.swift
git commit -m "feat(backup): add atomic SQLite backup/restore, JSON export, and E2E integration tests"
```

---

## Phase 2 Handoff Roadmap (Executed After Xcode.app Is Installed)

Once `xcodebuild -version` confirms Xcode is active on this Mac, we will write a dedicated Phase 2 plan building directly on the tested Phase 1 Swift packages:
1. **`HealthBridge` Target (iOS)**: `HKHealthStore` authorization, `HKAnchoredObjectQuery` weight/body-fat sync, 18:00–18:00 wake-up window sleep interval merger (Apple Watch > 3rd-party > iPhone), passive `external_activities` import, and `bundleIdentifier`-filtered write-back.
2. **`AppUI` Target (iOS 17+ SwiftUI + Swift Charts)**:
   - Native `MuscleMapView` rendering `MuscleMapGeometry` as interactive SwiftUI `Shape` paths (red primary / amber secondary / 7-day fatigue gradient).
   - 4-Tab architecture (`今日 / 训练 / 饮食 / 趋势`) + dismissible 30s onboarding TDEE/HealthKit card + Settings/Backup/CC BY 4.0 Attribution screen.
3. **`XcodeGen` (`project.yml`) + Verification**: Generate `PulseLog.xcodeproj`, run `xcodebuild build` & UI/Simulator verification on iOS Simulator.
