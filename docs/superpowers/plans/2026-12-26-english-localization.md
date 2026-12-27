# Pulse Log Full English Localization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver a complete, native iOS/watchOS English (`en`) localization for Pulse Log alongside Simplified Chinese (`zh-Hans`), including all UI copy, WatchApp, `Info.plist`, AI Coach prompts, 697 exercise descriptions, 167 seeded foods, 3 starter templates, and a Settings row jumping to iOS per-app language settings.

**Architecture:** Use standard `.lproj/Localizable.strings` bundles inside each SwiftPM module (`CoreDomain`, `HealthBridge`, `AppUI`) and Xcode target (`App`, `WatchApp`) for 100% compatibility with both pure `swift test` CI and XcodeGen builds. Keep SQLite schema untouched by resolving English exercise descriptions (`en.json`), seeded food labels (`foods_en.json`), and starter templates via immutable resource lookup tables in `MoveKitCatalog`.

**Tech Stack:** Swift 6.1, SwiftUI, Swift Testing, SwiftPM resources, XcodeGen (`project.yml`), `.lproj/Localizable.strings`, `InfoPlist.strings`, JSON catalog overlays, Python 3 validation script, GitHub Actions `macos-15` CI.

**Spec:** `docs/superpowers/specs/2026-12-26-english-localization-design.md`

## Global Constraints

- Swift 6.1 strict concurrency (`Sendable`, `@MainActor`); Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`) only—never `XCTest`.
- `CoreDomain` must remain pure Swift with zero `SwiftUI`, `SQLite`, or `WatchConnectivity` imports.
- Never modify existing SQLite migrations (`v1_initial`, `v2_birth_month`) in `Sources/LocalDatabase/AppDatabase.swift`.
- `project.yml` is the XcodeGen source of truth; preserve `App/Resources/Exercise3DData` as `type: folder` and `App/PulseLog-Personal.entitlements` as default.
- Keep `defaultLocalization: "zh-Hans"` in `Package.swift`; keep metric units (`kg`, `cm`, `ml`, `kcal`).
- Work on `feat/english-localization` with Conventional Commits; verify full suite via GitHub Actions `macos-15` CI (`./scripts/test.sh`).

## Review Focus

- **User-edited starter templates & custom foods:** If a user renames a starter template (`starter-full-body`) or creates a custom food (`isCustom == true`), English display lookup must NOT overwrite their custom text with a canned English string.
- **Format specifier & argument order parity:** Mismatched `%@` / `%d` / `%.1f` placeholders between `zh-Hans` and `en` `.strings` entries crash `String(format:)` at runtime; every format key must be statically checked by `scripts/check_l10n.py`.
- **Fallback for missing/unknown locale identifiers:** Devices set to `zh-Hant`, `en-GB`, `en-AU`, or `ja` must resolve cleanly (`zh-*` -> `.zhHans`, everything else -> `.en`) without crashing or returning raw translation keys.
- **Bilingual food & exercise search:** In English mode, searching `"chicken"` or `"bench press"` must match localized food names and `Exercise.nameEn` / `aliases`, even though SQLite `foods.name` still stores the seeded Chinese text.
- **Existing tests under macOS CI (`en_US` runner locale):** GitHub Actions `macos-15` runs in `en_US` by default; existing tests asserting Chinese strings (e.g., `BodyMetricsCalculatorTests`, `AICoachTests`, `FreeAccountSyncEnginesTests`) must remain passing without brittle locale assumptions.

---

### Task 1: Localization Infrastructure, Build Config & Validator Script

**Files:**
- Modify: `Package.swift`
- Modify: `project.yml`
- Create: `Sources/CoreDomain/Localization/AppLanguage.swift`
- Create: `scripts/check_l10n.py`
- Test: `Tests/CoreDomainTests/AppLanguageTests.swift`

**Interfaces:**
- Produces:
  - `public enum AppLanguage: String, Sendable, Equatable, CaseIterable { case zhHans = "zh-Hans"; case en = "en" }`
  - `AppLanguage.current: AppLanguage`
  - `AppLanguage.resolve(preferredLocalizations: [String]) -> AppLanguage`
  - `AppLanguage.bundle(for baseBundle: Bundle) -> Bundle`
  - `public func localizedString(_ key: String, bundle: Bundle, language: AppLanguage? = nil) -> String`
  - `public func localizedFormat(_ key: String, bundle: Bundle, language: AppLanguage? = nil, _ args: CVarArg...) -> String`

- [ ] **Step 1: Add `AppLanguage.swift` in `Sources/CoreDomain/Localization/AppLanguage.swift`**
  Implement `AppLanguage` with `.zhHans` and `.en`, `resolve(preferredLocalizations:)` (`zh*` -> `.zhHans`, otherwise `.en`), `current` reading `Bundle.main.preferredLocalizations` then `Locale.preferredLanguages`, `bundle(for:)` resolving `<lproj>` inside any SwiftPM `Bundle.module` (with safe fallback to `baseBundle`), and `localizedString` / `localizedFormat`.
- [ ] **Step 2: Configure resources in `Package.swift` and regions in `project.yml`**
  - In `Package.swift`, add `resources: [.process("Resources")]` to `CoreDomain`, `HealthBridge`, and `AppUI`.
  - In `project.yml`, add `developmentRegion: zh-Hans` and `knownRegions: [zh-Hans, en]` under `options`.
- [ ] **Step 3: Create `scripts/check_l10n.py`**
  Validates: (a) `.strings` syntax (`"key" = "value";`), (b) 100% key parity between every `zh-Hans.lproj` and `en.lproj` pair, (c) printf format specifier parity (`%@`, `%d`, `%lld`, `%.1f`, etc.), (d) JSON integrity for `en.json` (matching all 697 slugs in `exercises.json`) and `foods_en.json` (matching all 167 IDs in `foods_zh_cn.json`), and (e) optional `--strict-swift` check flagging unlocalized Chinese string literals in production Swift files.
- [ ] **Step 4: Write Swift Testing unit tests in `Tests/CoreDomainTests/AppLanguageTests.swift`**
  Test `AppLanguage.resolve` for `["zh-Hans-CN"]`, `["zh-Hant-TW"]`, `["en-US"]`, `["en-GB"]`, `["ja-JP"]`, and `[]` (fallback `.zhHans`).
- [ ] **Step 5: Run `python3 scripts/check_l10n.py` and commit**
  ```bash
  git add Package.swift project.yml Sources/CoreDomain/Localization/AppLanguage.swift scripts/check_l10n.py Tests/CoreDomainTests/AppLanguageTests.swift
  git commit -m "feat(l10n): add AppLanguage foundation, package resources, and l10n validator"
  ```

---

### Task 2: CoreDomain Localization & Bilingual AI Coach Prompts

**Files:**
- Create: `Sources/CoreDomain/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `Sources/CoreDomain/Resources/en.lproj/Localizable.strings`
- Modify: `Sources/CoreDomain/Models/CommonTypes.swift`
- Modify: `Sources/CoreDomain/Models/Exercise.swift`
- Modify: `Sources/CoreDomain/Models/Nutrition.swift`
- Modify: `Sources/CoreDomain/Calculators/BodyMetricsCalculator.swift`
- Modify: `Sources/CoreDomain/Models/AICoachModels.swift`
- Test: `Tests/CoreDomainTests/CoreDomainLocalizationTests.swift`

**Interfaces:**
- Consumes: `AppLanguage`, `localizedString`, `localizedFormat` from Task 1.
- Produces:
  - `MuscleGroup.localizedName(for language: AppLanguage = .current) -> String` (keeps `zhName` and `canonicalName` intact for backward compatibility)
  - `Exercise.localizedName(for language: AppLanguage = .current) -> String`
  - `BMICategory.localizedLabel(for language: AppLanguage = .current) -> String` (keeps `zhLabel` intact)
  - `SleepStage.localizedName(for language: AppLanguage = .current) -> String` (keeps `zhLabel` intact)
  - `AICoachPreset.localizedDisplayName(for language: AppLanguage = .current) -> String` (keeps `displayName` returning `localizedDisplayName()`)
  - `AICoachPromptBuilder.buildWorkoutMessages(request:allowedExercises:language:)` and `buildWeeklyDigestMessages(input:language:)` defaulting `language: AppLanguage = .current` (and explicit language parameter for deterministic tests).

- [ ] **Step 1: Add `CoreDomain` `.lproj/Localizable.strings` (`zh-Hans` & `en`)**
  Cover BMI categories, sleep stages, AI Coach preset names, and AI Coach prompt templates/labels.
- [ ] **Step 2: Update `CommonTypes.swift`, `Exercise.swift`, `BodyMetricsCalculator.swift`, `AICoachModels.swift`**
  Add language-aware localized helpers while preserving existing `zhName` / `zhLabel` properties so existing `CoreDomainTests` continue to pass regardless of CI runner locale. Update `AICoachPromptBuilder` to emit clean English system/user prompts when `language == .en` (instructing the LLM to output English `title`, `notes`, `note`, and digest text while preserving the exact JSON schema) and Chinese prompts when `language == .zhHans`.
- [ ] **Step 3: Write `Tests/CoreDomainTests/CoreDomainLocalizationTests.swift`**
  Verify `MuscleGroup.localizedName`, `Exercise.localizedName` (including empty fallback), `BMICategory.localizedLabel`, `SleepStage.localizedName`, `AICoachPreset.localizedDisplayName`, and `AICoachPromptBuilder` in both `.zhHans` and `.en`.
- [ ] **Step 4: Run `python3 scripts/check_l10n.py` and commit**
  ```bash
  git add Sources/CoreDomain Tests/CoreDomainTests/CoreDomainLocalizationTests.swift
  git commit -m "feat(core): localize CoreDomain models and bilingual AI Coach prompts"
  ```

---

### Task 3: MoveKitCatalog Full English Catalog (697 Exercises, 167 Foods, 3 Starter Templates)

**Files:**
- Create: `Sources/MoveKitCatalog/Resources/en.json`
- Create: `Sources/MoveKitCatalog/Resources/foods_en.json`
- Create: `Sources/MoveKitCatalog/LocalizedCatalog.swift`
- Test: `Tests/MoveKitCatalogTests/LocalizedCatalogTests.swift`

**Interfaces:**
- Consumes: `AppLanguage`, `Exercise`, `FoodItem`, `WorkoutTemplate` from `CoreDomain`.
- Produces:
  - `public struct LocalizedCatalog: Sendable` (with `public static let shared = LocalizedCatalog()`)
  - `localizedDescription(for exercise: Exercise, language: AppLanguage = .current) -> String`
  - `localizedName(for food: FoodItem, language: AppLanguage = .current) -> String`
  - `localizedCategory(for food: FoodItem, language: AppLanguage = .current) -> String`
  - `localizedCategoryName(_ rawCategory: String, language: AppLanguage = .current) -> String`
  - `localizedServingLabel(for food: FoodItem, language: AppLanguage = .current) -> String`
  - `matchesSearch(food: FoodItem, query: String) -> Bool`
  - `localizedTemplateName(for template: WorkoutTemplate, language: AppLanguage = .current) -> String`
  - `localizedTemplateNotes(for template: WorkoutTemplate, language: AppLanguage = .current) -> String?`

- [ ] **Step 1: Generate `Sources/MoveKitCatalog/Resources/en.json` for all 697 exercises**
  Create a high-quality, concise English exercise description for every `slug` in `exercises.json` (matching the structure of `zh-CN.json`), covering form cues, primary movement, and safety/control points. Verify 697/697 slugs present and zero Chinese characters in `en.json`.
- [ ] **Step 2: Create `Sources/MoveKitCatalog/Resources/foods_en.json` for all 167 seeded foods**
  Translate every `seed-food-*` entry's `name`, `category` (8 categories: `Staples`, `Nuts & Oils`, `Common Meals`, `Fruits`, `Meat, Eggs & Dairy`, `Vegetables`, `Soy Products`, `Drinks & Supplements`), and `defaultServingLabel` (e.g., `"1 bowl"`, `"1 cup"`, `"100 g"`, `"1 scoop"`). Verify 167/167 IDs present and zero Chinese characters.
- [ ] **Step 3: Implement `Sources/MoveKitCatalog/LocalizedCatalog.swift`**
  Load `en.json` and `foods_en.json` from `Bundle.module` lazily/safely. Preserve custom foods (`isCustom == true`) and user-renamed starter templates (only substitute English starter name/notes when `template.isStarter` and stored `name`/`notes` still match the original Chinese seed value). Implement `matchesSearch(food:query:)` matching both Chinese and English names/categories.
- [ ] **Step 4: Write `Tests/MoveKitCatalogTests/LocalizedCatalogTests.swift`**
  Verify: all 697 exercises have non-empty English descriptions; all 167 seeded foods have non-empty English name/category/serving label; custom foods and user-renamed starter templates are NOT overwritten; bilingual search matches `"Chicken"` and `"鸡胸肉"`.
- [ ] **Step 5: Run `python3 scripts/check_l10n.py` and commit**
  ```bash
  git add Sources/MoveKitCatalog Tests/MoveKitCatalogTests/LocalizedCatalogTests.swift
  git commit -m "feat(catalog): add English descriptions for 697 exercises, 167 foods, and starter templates"
  ```

---

### Task 4: HealthBridge Localization

**Files:**
- Create: `Sources/HealthBridge/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `Sources/HealthBridge/Resources/en.lproj/Localizable.strings`
- Modify: `Sources/HealthBridge/CoreMotionAdapter.swift`
- Modify: `Sources/HealthBridge/HealthKitAdapter.swift`
- Modify: `Sources/HealthBridge/MotionActivityAggregator.swift`
- Modify: `Sources/HealthBridge/ShortcutsSyncParser.swift`
- Test: `Tests/HealthBridgeTests/HealthBridgeLocalizationTests.swift`

**Interfaces:**
- Consumes: `AppLanguage`, `localizedString`, `localizedFormat` from Task 1.
- Produces: Localized error descriptions and status/activity labels across `HealthBridge` while keeping Shortcuts URL query parsing backward-compatible with both Chinese and English values.

- [ ] **Step 1: Add `HealthBridge` `.lproj/Localizable.strings` (`zh-Hans` & `en`)**
  Extract all 42 Chinese string literals from the 4 `HealthBridge` Swift files into clean, structured keys.
- [ ] **Step 2: Update the 4 `HealthBridge` Swift files**
  Replace hardcoded Chinese strings with `localizedString(..., bundle: .module)` / `localizedFormat(..., bundle: .module, ...)`. Preserve Chinese + English keyword parsing in `ShortcutsSyncParser` so existing Chinese Shortcuts and new English Shortcuts both work.
- [ ] **Step 3: Write `Tests/HealthBridgeTests/HealthBridgeLocalizationTests.swift`**
  Verify key resolution in both `.zhHans` and `.en` and ensure existing `FreeAccountSyncEnginesTests` remain green.
- [ ] **Step 4: Run `python3 scripts/check_l10n.py` and commit**
  ```bash
  git add Sources/HealthBridge Tests/HealthBridgeTests/HealthBridgeLocalizationTests.swift
  git commit -m "feat(health): localize HealthBridge errors, status messages, and sync labels"
  ```

---

### Task 5: AppUI Localization & Settings Language Entry

**Files:**
- Create: `Sources/AppUI/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `Sources/AppUI/Resources/en.lproj/Localizable.strings`
- Create: `Sources/AppUI/Localization/AppUIL10n.swift`
- Modify: All 22 Swift files in `Sources/AppUI/` containing Chinese strings:
  - `RootTabView.swift`, `Components/MuscleMapView.swift`, `State/AppEnvironment.swift`, `Services/AICoachService.swift`
  - `Features/Dashboard/DashboardView.swift`, `OnboardingTargetsSheet.swift`, `QuickMetricSheets.swift`
  - `Features/Nutrition/NutritionView.swift`, `AddFoodSheet.swift`
  - `Features/Trends/TrendsView.swift`
  - `Features/Settings/SettingsView.swift`, `ShortcutsSyncGuideSheet.swift`
  - `Features/Workout/WorkoutTabView.swift`, `ActiveWorkoutView.swift`, `ExerciseLibraryView.swift`, `ExerciseDetailView.swift`, `Exercise3DPlayerCard.swift`, `AICoachSheet.swift`, `CreateCustomExerciseSheet.swift`, `SetActionCountdownBar.swift`, `TemplateEditorSheet.swift`, `WorkoutSummarySheet.swift`
- Test: `Tests/AppUITests/AppUILocalizationTests.swift`

**Interfaces:**
- Consumes: `AppLanguage`, `localizedString`, `localizedFormat` (Task 1), `MuscleGroup.localizedName`, `Exercise.localizedName`, `AICoachPromptBuilder` (Task 2), `LocalizedCatalog` (Task 3).
- Produces: Fully localized iOS SwiftUI UI + Settings "Language / 语言" row opening `UIApplication.openSettingsURLString`.

- [ ] **Step 1: Create `AppUIL10n.swift` helper**
  Provide concise `L10n.t(_ key: String)` and `L10n.f(_ key: String, _ args: CVarArg...)` backed by `Bundle.module` for `AppUI`.
- [ ] **Step 2: Localize Dashboard, Nutrition, Trends, RootTab, Components, State, Services**
  Update all 10 files (`RootTabView`, `MuscleMapView`, `AppEnvironment`, `AICoachService`, `DashboardView`, `OnboardingTargetsSheet`, `QuickMetricSheets`, `NutritionView`, `AddFoodSheet`, `TrendsView`) to use `L10n` + `LocalizedCatalog` (foods, categories, serving labels, bilingual food search) + `MuscleGroup.localizedName()`.
- [ ] **Step 3: Localize Workout feature views (10 files)**
  Update `WorkoutTabView`, `ActiveWorkoutView`, `ExerciseLibraryView`, `ExerciseDetailView`, `Exercise3DPlayerCard`, `AICoachSheet`, `CreateCustomExerciseSheet`, `SetActionCountdownBar`, `TemplateEditorSheet`, `WorkoutSummarySheet` to use `L10n`, `Exercise.localizedName()`, `LocalizedCatalog.shared.localizedDescription(for:)`, and `LocalizedCatalog.shared.localizedTemplateName/Notes`.
- [ ] **Step 4: Localize Settings views & add Language row**
  Update `SettingsView.swift` and `ShortcutsSyncGuideSheet.swift`. In `SettingsView`, add a **Language / 语言** row displaying the current language (`简体中文` / `English`) and opening `UIApplication.openSettingsURLString` via `@Environment(\.openURL)` on iOS (`#if os(iOS)`).
- [ ] **Step 5: Complete `Sources/AppUI/Resources/{zh-Hans,en}.lproj/Localizable.strings` and add `AppUILocalizationTests.swift`**
  Verify every key resolves in both `.zhHans` and `.en` with zero missing translations.
- [ ] **Step 6: Run `python3 scripts/check_l10n.py` and commit**
  ```bash
  git add Sources/AppUI Tests/AppUITests/AppUILocalizationTests.swift
  git commit -m "feat(ui): localize AppUI views and add Language entry in Settings"
  ```

---

### Task 6: iOS App & watchOS WatchApp Localization

**Files:**
- Create: `App/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `App/Resources/en.lproj/Localizable.strings`
- Create: `App/Resources/zh-Hans.lproj/InfoPlist.strings`
- Create: `App/Resources/en.lproj/InfoPlist.strings`
- Modify: `App/PulseLogApp.swift`
- Modify: `App/PhoneWatchBridge.swift`
- Create: `WatchApp/Resources/zh-Hans.lproj/Localizable.strings`
- Create: `WatchApp/Resources/en.lproj/Localizable.strings`
- Create: `WatchApp/Resources/zh-Hans.lproj/InfoPlist.strings`
- Create: `WatchApp/Resources/en.lproj/InfoPlist.strings`
- Modify: `WatchApp/ContentView.swift`
- Modify: `WatchApp/WatchSessionManager.swift`

**Interfaces:**
- Consumes: `AppLanguage`, `Exercise.localizedName()`, `LocalizedCatalog` (from `App` side when building `WatchSnapshot` active exercise name).
- Produces: Localized iOS & watchOS entry targets and system permission prompts.

- [ ] **Step 1: Add `InfoPlist.strings` and `Localizable.strings` for `App` and `WatchApp`**
  Localize `CFBundleDisplayName` (`Pulse Log`), `NSMotionUsageDescription`, `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, and all 27 strings across `PulseLogApp`, `PhoneWatchBridge`, `WatchApp/ContentView`, and `WatchApp/WatchSessionManager`.
- [ ] **Step 2: Update `App/` and `WatchApp/` Swift files**
  Replace hardcoded Chinese strings with `NSLocalizedString(..., comment: "")` / `String(localized:)`. Ensure `PhoneWatchBridge` keeps `WatchSnapshot` fingerprint and `WatchSessionManager` cache 100% backward-compatible.
- [ ] **Step 3: Run `python3 scripts/check_l10n.py --strict-swift` and commit**
  ```bash
  git add App WatchApp
  git commit -m "feat(app,watch): localize iOS App, WatchApp, and InfoPlist permissions"
  ```

---

### Task 7: Full Verification, CI Run & Pull Request

**Files:**
- Modify (if needed): any test fixtures in `Tests/` that break under `en_US` macOS CI locale.

- [ ] **Step 1: Run full local static verification**
  Run `python3 scripts/check_l10n.py --strict-swift` and verify exit code `0` (all `.strings` valid, 100% key & format parity, 697/697 exercises, 167/167 foods, zero unintended hardcoded Chinese UI strings).
- [ ] **Step 2: Push `feat/english-localization` and open PR**
  Push branch with `git push -u origin feat/english-localization` and create a PR via `gh pr create`.
- [ ] **Step 3: Verify GitHub Actions `macos-15` CI (`./scripts/test.sh`)**
  Wait for CI to complete via `gh pr checks`; if any Swift 6 concurrency warning/error or test assertion fails on macOS, fix it, re-push, and confirm CI passes 100% green before reporting completion.
