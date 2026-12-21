# PulseLog Phase 2 (iOS SwiftUI App & HealthKit) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (Native, preserved from Phase 1) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the complete native iOS 17+ SwiftUI app (`HealthBridge`, `AppUI`, and `PulseLog.xcodeproj` app shell) on top of the verified Phase 1 core (`CoreDomain`, `LocalDatabase`, `MoveKitCatalog`), verified via both `swift test` and `xcodebuild` against the iOS Simulator SDK.

**Architecture:** Extend root `Package.swift` with two new modules: `HealthBridge` (pure Swift `SleepAggregationEngine` + `#if canImport(HealthKit)` `HealthKitAdapter`) and `AppUI` (iOS 17+ SwiftUI `@Observable` `AppStore`, native `MuscleMapView` rendering `MuscleMapGeometry`, 4-Tab feature views with Swift Charts, backup/restore UI, and CC BY 4.0 attribution). A thin `App/` iOS application shell (`PulseLog.xcodeproj` + `project.yml`) links the local Swift package so the user can open and press `⌘R` in Xcode 27.3 immediately.

**Tech Stack:** Swift 6.1+, SwiftUI (iOS 17.0+, `@Observable`), Swift Charts, HealthKit (`HKHealthStore`, `HKAnchoredObjectQuery`), UserNotifications (rest timer alerts), Xcode 27.3 (`xcodebuild -sdk iphonesimulator`), XcodeGen (`project.yml`) + committed `PulseLog.xcodeproj`.

**Spec:** `docs/specs/2026-12-21-ios-health-app-design.md`

## Global Constraints

- Minimum iOS deployment target: **iOS 17.0+**.
- Pure Local-First SQLite (`LocalDatabase`): zero CloudKit / SwiftData dependencies.
- Fixed daily calorie target: never add Apple Health active calories back into daily intake allowance; external Apple Health workouts stay isolated in `external_activities` and render only as passive reference cards.
- Graceful HealthKit denial: denying or skipping Apple Health permissions must never crash, block onboarding, or disable manual weight/sleep/workout logging.
- Commercial Release compliance: `AppStore` defaults to `VectorAnatomyMediaProvider` in Release builds; Settings > About displays verbatim `Exercise data by MoveKit (https://movekit.com), licensed under CC BY 4.0.` and MIT `muscle-map` notice.
- All Phase 1 tests (40/40) and new Phase 2 unit tests must remain green via `./scripts/test.sh`, and `PulseLog.xcodeproj` must compile cleanly with `xcodebuild -project PulseLog.xcodeproj -scheme PulseLog -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`.

## Review Focus

1. **Cross-midnight & overlapping multi-device HealthKit sleep samples**: Apple Watch + iPhone samples spanning 23:00–07:30 across midnight must bucket to wake-up day (`18:00–18:00` window), deduplicate overlaps preferring Watch > 3rd-party > iPhone, and never double-count total sleep minutes (pinned in Task 1).
2. **HealthKit echo/loop prevention & denied-permission resilience**: samples written by PulseLog (matching `Bundle.main.bundleIdentifier`) must be filtered out on pull, and denied HealthKit auth must return cleanly without throwing fatal errors into UI (pinned in Task 1).
3. **Active workout inline editing across all 4 `ExerciseTrackingType` modes**: switching between weighted barbell lifts, bodyweight pull-ups, timed planks, and cardio must display matching input columns and never crash on `nil` weight/reps/duration (pinned in Task 4).
4. **Live database reload after `.sqlite` backup restore**: restoring a `.sqlite` backup in Settings must close the live `AppDatabase`, swap safely via `BackupService.restoreSQLiteBackup(from:replacing: AppDatabase)`, rebind all repositories in `AppStore`, and refresh every tab cleanly (pinned in Task 2 & Task 5).
5. **1-tap frictionless logging invariant**: Dashboard water buttons (`+200ml / +250ml / +500ml` + Undo) and workout set completion checkboxes must commit in a single tap without modal confirmation dialogs (pinned in Task 3 & Task 4).

---

## File Structure

```text
Package.swift                                          # Add HealthBridge, AppUI, HealthBridgeTests, AppUITests
docs/superpowers/plans/2026-12-21-phase2-ios-app.md    # Copy of approved Phase 2 plan
Sources/
├── HealthBridge/
│   ├── SleepAggregationEngine.swift                   # Pure Swift 18:00-18:00 wake-up window & Watch>3P>iPhone overlap merger
│   └── HealthKitAdapter.swift                         # #if canImport(HealthKit) HKHealthStore sync, write-back & echo filter
└── AppUI/
    ├── Theme/
    │   └── AppTheme.swift                             # Apple Health minimal palette (Coral Red, Water Blue, Nutrition Green, Sleep Indigo)
    ├── State/
    │   └── AppEnvironment.swift                       # @MainActor @Observable AppStore, seeding, live restore rebind, rest timer
    ├── Components/
    │   ├── MuscleMapView.swift                        # Native SwiftUI Shape rendering MIT MuscleMapGeometry (front/back, highlight, heatmap)
    │   └── RingProgressView.swift                     # Reusable Apple Fitness-style calorie/water ring & macro bars
    ├── RootTabView.swift                              # 4-Tab root shell (今日 / 训练 / 饮食 / 趋势) + Settings sheet
    └── Features/
        ├── Dashboard/
        │   ├── DashboardView.swift                    # Calorie ring, 1-tap water card, active/planned workout, weight/sleep cards, external badge
        │   ├── OnboardingTargetsSheet.swift           # 30s Mifflin-St Jeor TDEE setup + HealthKit authorization
        │   └── QuickMetricSheets.swift                # Fast manual weight & sleep entry sheets
        ├── Workout/
        │   ├── WorkoutTabView.swift                   # Dual segment: My Plans & Quick Start / MoveKit 697 Library
        │   ├── TemplateEditorSheet.swift              # Create/edit custom workout templates
        │   ├── ExerciseLibraryView.swift              # CJK/English/alias search + interactive MuscleMapView filter + equipment pills
        │   ├── ExerciseDetailView.swift               # Red-highlighted target muscles + CC BY 4.0 zh description + mode-aware PR
        │   ├── CreateCustomExerciseSheet.swift        # Add user custom exercise
        │   ├── ActiveWorkoutView.swift                # Inline set logger by trackingType, last-set prefill, floating rest timer capsule
        │   └── WorkoutSummarySheet.swift              # Post-session volume, duration, worked muscles map, HealthKit write-back status
        ├── Nutrition/
        │   ├── NutritionView.swift                    # Date switcher, 4 meal groups, 1-tap copy previous meal, water log timeline
        │   └── AddFoodSheet.swift                     # Favorites, 167 Chinese food search, custom food creator, 3s quick-calorie tab
        ├── Trends/
        │   └── TrendsView.swift                       # 7/30/90d picker, 7-day muscle heatmap, Swift Charts weight/sleep/volume + check-in grid
        └── Settings/
            └── SettingsView.swift                     # Targets, HealthKit sync status, .sqlite backup/restore, .json export, CC BY 4.0 Attribution
App/
├── PulseLogApp.swift                                  # @main iOS SwiftUI entry point
├── Info.plist                                         # Display name 轻练健康, HealthKit & Notification usage descriptions
├── PulseLog.entitlements                              # com.apple.developer.healthkit
└── Assets.xcassets/                                   # Coral Red AccentColor + AppIcon placeholder
project.yml                                            # XcodeGen specification
PulseLog.xcodeproj/project.pbxproj                     # Ready-to-open Xcode 27.3 project linked to local Package.swift
Tests/
├── HealthBridgeTests/
│   └── SleepAggregationEngineTests.swift              # Cross-midnight, Watch>iPhone overlap dedup, awake gaps, empty input
└── AppUITests/
    └── AppStoreTests.swift                            # Cold-start seeding, 1-tap water/undo, backup restore rebind, muscle path conversion
```

---

### Task 1: `HealthBridge` — Pure Swift `SleepAggregationEngine` & iOS `HealthKitAdapter`

**Files:**
- Modify: `Package.swift` (add `HealthBridge`, `HealthBridgeTests`, `AppUI`, `AppUITests` targets)
- Create: `docs/superpowers/plans/2026-12-21-phase2-ios-app.md`
- Create: `Sources/HealthBridge/SleepAggregationEngine.swift`
- Create: `Sources/HealthBridge/HealthKitAdapter.swift`
- Test: `Tests/HealthBridgeTests/SleepAggregationEngineTests.swift`

**Interfaces:**
- Consumes: `CoreDomain` (`SleepLog`, `BodyMetric`, `ExternalActivity`, `WorkoutSession`, `WaterLog`, `HealthDataSourceProtocol`, `DateKey`), `LocalDatabase` (`AppDatabase`, `HealthMetricsRepository`).
- Produces:
  - `SleepStage: String, Sendable` (`asleepCore`, `asleepDeep`, `asleepREM`, `asleepUnspecified`, `awake`)
  - `SleepSourceTier: Int, Comparable, Sendable` (`appleWatch = 3`, `thirdPartyWearable = 2`, `iphone = 1`, `other = 0`)
  - `RawSleepSample: Sendable` (`start: Date`, `end: Date`, `stage: SleepStage`, `sourceTier: SleepSourceTier`, `bundleIdentifier: String`)
  - `SleepAggregationEngine.aggregate(samples: [RawSleepSample], timeZone: TimeZone = .current, nowMs: Int64) -> [SleepLog]`
  - `NoOpHealthDataSource: HealthDataSourceProtocol` (safe fallback for simulators/unsupported devices/tests)
  - `#if canImport(HealthKit)` `HealthKitAdapter: HealthDataSourceProtocol` (with `isHealthDataAvailable`, `requestAuthorization()`, `syncRecentBodyMetricsAndSleep(days:)`, `writeWorkoutSession(_:)`, `writeWaterLog(_:)`, `writeBodyMetric(_:)`, `deleteSample(uuidString:)`).

- [ ] **Step 1: Update `Package.swift` and write failing `SleepAggregationEngineTests`**

Tests verify:
- `testCrossMidnightSleepAssignsToWakeUpDateKey()`: sleep from `2026-12-20 23:30` to `2026-12-21 07:15` produces a single `SleepLog` with `dateKey == "2026-12-21"`, `externalId == "sleep-2026-12-21"`, `totalMinutes == 465`.
- `testOverlappingWatchAndIPhoneSamplesPreferAppleWatchWithoutDoubleCounting()` (**Review Focus #1**): Apple Watch logs Deep (60m) + Core (240m) + REM (90m) = 390m while iPhone simultaneously logs Unspecified (420m overlapping) → merged total is `420m` (Watch stages preserved + only non-overlapping iPhone tail counted, zero double-counting).
- `testEchoFilterDropsSamplesFromOwnBundleIdentifier()` (**Review Focus #2**): samples whose `bundleIdentifier == ownBundleId` are ignored.
- `testAwakeAndZeroLengthSamplesAreExcluded()`: `awake` intervals and `end <= start` samples do not inflate `totalMinutes`.

- [ ] **Step 2: Run `./scripts/test.sh --filter HealthBridgeTests` to verify failure**
Expected: FAIL (`SleepAggregationEngine` not defined).

- [ ] **Step 3: Implement `SleepAggregationEngine.swift` and `HealthKitAdapter.swift`**

Sweep-line interval partitioning by descending `SleepSourceTier` within each `18:00 (D-1) ..< 18:00 (D)` wake-up window; full `#if canImport(HealthKit)` adapter using `HKHealthStore`, `HKAnchoredObjectQuery` / `HKSampleQuery`, `bundleIdentifier` echo filtering, and graceful denial handling.

- [ ] **Step 4: Run `./scripts/test.sh --filter HealthBridgeTests` to verify pass**
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Package.swift docs/superpowers/plans/2026-12-21-phase2-ios-app.md Sources/HealthBridge Tests/HealthBridgeTests
git commit -m "feat(health): add HealthBridge sleep interval aggregator and HealthKit adapter"
```

---

### Task 2: `AppUI` Design System, `@Observable AppStore`, & Native `MuscleMapView`

**Files:**
- Create: `Sources/AppUI/Theme/AppTheme.swift`
- Create: `Sources/AppUI/State/AppEnvironment.swift`
- Create: `Sources/AppUI/Components/MuscleMapView.swift`
- Create: `Sources/AppUI/Components/RingProgressView.swift`
- Test: `Tests/AppUITests/AppStoreTests.swift`

**Interfaces:**
- Consumes: `CoreDomain`, `LocalDatabase`, `MoveKitCatalog`, `HealthBridge`.
- Produces:
  - `AppTheme`: adaptive SwiftUI colors (`coralAccent`, `waterBlue`, `nutritionGreen`, `sleepIndigo`, `cardBackground`, `pageBackground`) + card modifier.
  - `AppStore` (`@MainActor @Observable`):
    - `public init(database: AppDatabase, healthDataSource: any HealthDataSourceProtocol, mediaProvider: any ExerciseMediaProvider = VectorAnatomyMediaProvider()) throws`
    - `public func bootstrapCatalogIfNeeded() throws` (seeds 697 MoveKit exercises + 3 starter templates + 167 foods + loads `MuscleMapGeometry`)
    - `public func reloadAll() throws`
    - `public func addQuickWater(_ amountMl: Int) throws` / `public func undoLatestWater() throws`
    - `public func restoreBackup(from url: URL) throws` (**Review Focus #4**: closes live DB, restores atomically, rebinds all repositories, refreshes all published state)
    - Active workout state (`activeSession`, `activeSets`, `restTimerRemainingSec`, `startRestTimer(seconds:)`, `adjustRestTimer(delta:)`, `skipRestTimer()`).
  - `MuscleMapView`: SwiftUI view supporting `.highlight(primary: Set<MuscleGroup>, secondary: Set<MuscleGroup>)`, `.heatmap([MuscleGroup: MuscleHeatScore])`, and `.filter(selected: MuscleGroup?, onTap: (MuscleGroup) -> Void)` modes with front/back toggle.
  - `MusclePathShape: Shape`: pure coordinate-scaled `SwiftUI.Path` builder from `[SVGPathCommand]` (`viewBox 240×520`).

- [ ] **Step 1: Write failing `AppStoreTests` covering bootstrap, 1-tap water, and atomic backup restore rebind**

Tests verify:
- `testBootstrapSeedsCatalogTemplatesFoodsAndDefaultProfile()`: asserts 697 exercises, 3 starter templates, ≥160 foods, 16 muscles in `muscleMap`, and default profile (`2000 kcal / 2000 ml`).
- `testQuickWaterAddAndUndoUpdatesStateInOneCall()` (**Review Focus #5**): adds `+250ml`, `+500ml` → `todayWaterMl == 750` → undo → `todayWaterMl == 250`.
- `testRestoreBackupRebindsLiveDatabaseAndRefreshesState()` (**Review Focus #4**): exports backup on disk DB, mutates water total, calls `store.restoreBackup(from:)`, asserts `store.todayWaterMl` returns to pre-mutation value and subsequent writes succeed on the reopened DB.
- `testMusclePathBuilderConvertsAll16MusclesWithoutEmptyBounds()`: converts `MuscleMapGeometry` paths into `CGPath` inside `(240, 520)` rect and verifies non-empty bounding boxes for all 16 muscles.

- [ ] **Step 2: Run `./scripts/test.sh --filter AppUITests` to verify failure**
Expected: FAIL.

- [ ] **Step 3: Implement `AppTheme.swift`, `AppEnvironment.swift`, `MuscleMapView.swift`, and `RingProgressView.swift`**

Ensure `#if os(iOS)` guards only around iOS-only APIs (such as `UIImpactFeedbackGenerator`, `UIColor.systemGroupedBackground`, `.navigationBarTitleDisplayMode`) so `AppUI` compiles cleanly on BOTH macOS (`swift test`) and iOS Simulator (`xcodebuild`)!

- [ ] **Step 4: Run `./scripts/test.sh --filter AppUITests` to verify pass**
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/AppUI/Theme Sources/AppUI/State Sources/AppUI/Components Tests/AppUITests/AppStoreTests.swift
git commit -m "feat(ui): add AppTheme, @Observable AppStore, and native MIT MuscleMapView"
```

---

### Task 3: Tab 1 (`DashboardView` + 30s Onboarding) & Tab 3 (`NutritionView` + Lightweight Meal/Water Logging)

**Files:**
- Create: `Sources/AppUI/Features/Dashboard/DashboardView.swift`
- Create: `Sources/AppUI/Features/Dashboard/OnboardingTargetsSheet.swift`
- Create: `Sources/AppUI/Features/Dashboard/QuickMetricSheets.swift`
- Create: `Sources/AppUI/Features/Nutrition/NutritionView.swift`
- Create: `Sources/AppUI/Features/Nutrition/AddFoodSheet.swift`
- Modify: `Tests/AppUITests/AppStoreTests.swift` (add onboarding TDEE save + copy meal group UI-store flow tests)

**Interfaces:**
- Consumes: `AppStore`, `AppTheme`, `RingProgressView`, `CoreDomain` (`NutritionCalculator`, `MealType`, `BodyMetricType`).
- Produces:
  - `DashboardView`: dismissible 30s onboarding card, fixed calorie ring + P/C/F bars, 1-tap water card (`+200ml / +250ml / +500ml` + Undo), active/pinned workout card, weight & sleep summary cards, passive external activity banner.
  - `OnboardingTargetsSheet`: biological sex, birth year, height, current weight, activity level, goal (`减脂/维持/增肌`), live Mifflin-St Jeor preview, Save + optional Apple Health connect.
  - `NutritionView` & `AddFoodSheet`: date picker strip, 4 meal sections, 1-tap `"复制昨日同餐"`, favorite food chips, 167 Chinese food search with serving/gram calculator, custom food sheet, 3s quick-calorie entry, and daily water timeline with delete.

- [ ] **Step 1: Add failing `AppStore` flow tests for onboarding TDEE persistence, quick calorie log, and copy previous meal**

- [ ] **Step 2: Run `./scripts/test.sh --filter AppUITests` to verify failure**

- [ ] **Step 3: Implement `DashboardView`, `OnboardingTargetsSheet`, `QuickMetricSheets`, `NutritionView`, `AddFoodSheet` and corresponding `AppStore` actions**

- [ ] **Step 4: Run `./scripts/test.sh --filter AppUITests` to verify pass**

- [ ] **Step 5: Commit**

```bash
git add Sources/AppUI/Features/Dashboard Sources/AppUI/Features/Nutrition Sources/AppUI/State/AppEnvironment.swift Tests/AppUITests/AppStoreTests.swift
git commit -m "feat(ui): implement Dashboard, 30s onboarding TDEE sheet, and Nutrition/Water tab"
```

---

### Task 4: Tab 2 (`WorkoutTabView`, MoveKit 697 Library, & Active Workout Runner)

**Files:**
- Create: `Sources/AppUI/Features/Workout/WorkoutTabView.swift`
- Create: `Sources/AppUI/Features/Workout/TemplateEditorSheet.swift`
- Create: `Sources/AppUI/Features/Workout/ExerciseLibraryView.swift`
- Create: `Sources/AppUI/Features/Workout/ExerciseDetailView.swift`
- Create: `Sources/AppUI/Features/Workout/CreateCustomExerciseSheet.swift`
- Create: `Sources/AppUI/Features/Workout/ActiveWorkoutView.swift`
- Create: `Sources/AppUI/Features/Workout/WorkoutSummarySheet.swift`
- Modify: `Tests/AppUITests/AppStoreTests.swift` (add workout session flow + tracking-mode input spec tests)

**Interfaces:**
- Consumes: `AppStore`, `MuscleMapView`, `CoreDomain` (`Exercise`, `ExerciseTrackingType`, `WorkoutMetricsCalculator`, `SetType`).
- Produces:
  - `WorkoutTabView`: segmented `我的计划 / 动作库` view, 3 starter templates + custom templates + empty workout button.
  - `ExerciseLibraryView` & `ExerciseDetailView`: CJK/English/alias instant search, interactive `MuscleMapView` filter, equipment & difficulty filter chips, detail view with front/back red/amber muscle map + CC BY 4.0 Chinese description + mode-aware PR + custom exercise creator.
  - `ActiveWorkoutView` & `WorkoutSummarySheet`: inline set table adapting columns to `trackingType` (`weightedReps`: kg + reps; `bodyweightReps`: reps + optional +kg; `duration`: sec; `cardio`: min + km), previous-session reference placeholder, `W/正/D/F` set-type toggle, 1-tap complete triggering top floating rest timer capsule (`+15s / -15s / 跳过`), and post-session summary card with worked muscles map.

- [ ] **Step 1: Add failing tests for starting template session, inline set completion triggering rest timer, and all 4 tracking-type column layouts** (**Review Focus #3 & #5**)

- [ ] **Step 2: Run `./scripts/test.sh --filter AppUITests` to verify failure**

- [ ] **Step 3: Implement all 7 Workout views and `AppStore` active-session actions**

- [ ] **Step 4: Run `./scripts/test.sh --filter AppUITests` to verify pass**

- [ ] **Step 5: Commit**

```bash
git add Sources/AppUI/Features/Workout Sources/AppUI/State/AppEnvironment.swift Tests/AppUITests/AppStoreTests.swift
git commit -m "feat(ui): implement MoveKit 697 exercise library, templates, and active workout runner"
```

---

### Task 5: Tab 4 (`TrendsView` with Swift Charts), `SettingsView`, & `RootTabView`

**Files:**
- Create: `Sources/AppUI/Features/Trends/TrendsView.swift`
- Create: `Sources/AppUI/Features/Settings/SettingsView.swift`
- Create: `Sources/AppUI/RootTabView.swift`
- Modify: `Tests/AppUITests/AppStoreTests.swift` (add trends aggregation + attribution notice verification)

**Interfaces:**
- Consumes: `AppStore`, `MuscleMapView`, `DashboardView`, `WorkoutTabView`, `NutritionView`, `Charts` (Swift Charts).
- Produces:
  - `TrendsView`: `7天 / 30天 / 90天` range picker, 7-day Muscle Fatigue Heatmap (front & back `MuscleMapView` side-by-side + per-muscle set counts), Weight Curve Chart (`LineMark` + 7-day MA `LineMark` + target `RuleMark`), Sleep Duration `BarMark` chart (with target `RuleMark` & deep/REM/core summary), Weekly Volume `BarMark` + monthly check-in calendar grid.
  - `SettingsView`: daily targets editor, HealthKit authorization & manual sync button, `.sqlite` backup export (`fileExporter`) + atomic `.sqlite` restore (`fileImporter` with alert confirmation) + `.json` archive export, and About & Open-Source Attribution view displaying verbatim `Exercise data by MoveKit (https://movekit.com), licensed under CC BY 4.0.` + MIT `muscle-map` notice.
  - `RootTabView`: 4-Tab navigation shell (`今日 / 训练 / 饮食 / 趋势`) with top-right Settings entry and active-session full-screen cover.

- [ ] **Step 1: Add failing test verifying `AppStore` trends data + verbatim MoveKit CC BY 4.0 attribution constant**

- [ ] **Step 2: Run `./scripts/test.sh --filter AppUITests` to verify failure**

- [ ] **Step 3: Implement `TrendsView.swift`, `SettingsView.swift`, and `RootTabView.swift`**

- [ ] **Step 4: Run `./scripts/test.sh` to verify full macOS test suite passes**

- [ ] **Step 5: Commit**

```bash
git add Sources/AppUI/Features/Trends Sources/AppUI/Features/Settings Sources/AppUI/RootTabView.swift Tests/AppUITests/AppStoreTests.swift
git commit -m "feat(ui): add Swift Charts TrendsView, SettingsView with backup/attribution, and RootTabView"
```

---

### Task 6: iOS App Shell (`App/`), `project.yml`, `PulseLog.xcodeproj`, & Full `xcodebuild` iOS Verification

**Files:**
- Create: `App/PulseLogApp.swift`
- Create: `App/Info.plist`
- Create: `App/PulseLog.entitlements`
- Create: `App/Assets.xcassets/Contents.json`
- Create: `App/Assets.xcassets/AccentColor.colorset/Contents.json`
- Create: `App/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create: `project.yml`
- Create: `PulseLog.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `AppUI` (`RootTabView`, `AppStore`), `LocalDatabase` (`AppDatabase`), `HealthBridge` (`HealthKitAdapter`).
- Produces:
  - Ready-to-open `PulseLog.xcodeproj` (iOS 17.0+, Bundle ID `com.pulselog.app`, Display Name `轻练健康`) linking local Swift package `.` (`CoreDomain`, `LocalDatabase`, `MoveKitCatalog`, `HealthBridge`, `AppUI`).

- [ ] **Step 1: Create `App/` shell sources, `Info.plist`, `PulseLog.entitlements`, `Assets.xcassets`, `project.yml`, and `PulseLog.xcodeproj`**

- [ ] **Step 2: Verify full iOS Simulator build with `xcodebuild` (Xcode 27.3 iOS 27.3 SDK)**

Run: `xcodebuild -project PulseLog.xcodeproj -scheme PulseLog -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
Expected: `** BUILD SUCCEEDED **` with 0 errors.

- [ ] **Step 3: Run full unit test suite (`./scripts/test.sh`)**

Run: `./scripts/test.sh`
Expected: PASS — all tests across `CoreDomainTests`, `LocalDatabaseTests`, `MoveKitCatalogTests`, `HealthBridgeTests`, and `AppUITests` green.

- [ ] **Step 4: Commit**

```bash
git add App project.yml PulseLog.xcodeproj
git commit -m "feat(ios): add PulseLog iOS App shell, HealthKit entitlements, and Xcode project"
```
