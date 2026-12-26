# Pulse Log Full English Localization Design

Date: 2026-12-26
Branch: `feat/english-localization`

## Intent & Why

Pulse Log (极简健身) currently ships exclusively in Simplified Chinese (`zh-Hans`), with hardcoded Chinese strings across SwiftUI views, domain models, AI Coach prompts, HealthBridge messages, WatchApp, `Info.plist`, and seeded catalogs. Adding a complete English (`en`) localization opens the app to English-speaking users while preserving the existing `zh-Hans` experience as the default fallback.

## Goals

- Follow iOS/watchOS native system language (including per-app language selection in iOS Settings) seamlessly across iPhone and Apple Watch.
- Provide a **Language / 语言** row in `SettingsView` that displays the active app language and opens the app's iOS Settings page (`UIApplication.openSettingsURLString`).
- Localize **100% of user-facing strings** across `CoreDomain`, `HealthBridge`, `AppUI`, `App` (including `Info.plist` permission descriptions), and `WatchApp`.
- Deliver the **Full English Catalog**:
  - Reuse existing `Exercise.nameEn` and English aliases for all 697 MoveKit exercises, and add `Sources/MoveKitCatalog/Resources/en.json` with English descriptions for all 697 exercises (keyed by `slug`).
  - Add `Sources/MoveKitCatalog/Resources/foods_en.json` with English names, categories, and serving labels for all 167 seeded foods (keyed by `seed-food-*` ID), supporting bilingual search.
  - Add English names and notes for all 3 starter workout templates (keyed by `starter-*` ID).
- Localize AI Coach system prompts and context builders in `AICoachModels` so English users receive English workout drafts and weekly digests.
- Keep zero SQLite schema changes so existing users switching languages see immediate English content with no migration risk.

## Non-Goals

- Custom in-app language switcher / manual bundle hot-swapping inside SwiftUI.
- Imperial unit conversion (`lb`, `ft/in`, `fl oz`); metric units (`kg`, `cm`, `ml`, `kcal`) remain standard in this release.
- Replacing the 167 seeded foods with a separate Western-only nutrition database (we localize the existing 167 foods first).

## Anti-Goals

- Modifying existing SQLite migrations (`v1_initial`, `v2_birth_month`) in `AppDatabase.swift`.
- Breaking `CoreDomain` purity (must remain free of `SwiftUI`, `SQLite`, and `WatchConnectivity`).
- Leaving untranslated Chinese fallbacks visible in English mode (including AI Coach replies, WatchApp labels, or `Info.plist` permission prompts).
- Breaking existing Swift Testing suites on `zh-Hans` or `en` macOS CI runners.

## Constraints

- **Swift 6.1 & strict concurrency** (`Sendable`, `@MainActor`).
- **Swift Testing only** (`import Testing`, `@Suite`, `@Test`, `#expect`).
- **XcodeGen (`project.yml`) is the source of truth**; keep `App/Resources/Exercise3DData` as a folder reference (`type: folder`) and keep `App/PulseLog-Personal.entitlements` as default.
- **CI runs pure `swift test`** on `macos-15` (`.github/workflows/ci.yml`), not `xcodebuild`.

## Approaches Considered

### Option A (Selected): Standard `.lproj/Localizable.strings` + Independent English Catalog JSONs
- Each SwiftPM target (`CoreDomain`, `HealthBridge`, `AppUI`) and Xcode target (`App`, `WatchApp`) holds `zh-Hans.lproj/Localizable.strings` and `en.lproj/Localizable.strings` (plus `InfoPlist.strings` for `App` and `WatchApp`).
- `MoveKitCatalog` adds `en.json` (697 exercise descriptions) and `foods_en.json` (167 food localizations) alongside existing `zh-CN.json` and `foods_zh_cn.json`, exposed via a pure `LocalizedCatalog` lookup layer.
- **Why chosen:** 100% deterministic under both pure `swift test` (GitHub Actions CI) and XcodeGen iOS/watchOS builds. Enables automated key-parity and syntax validation scripts plus deterministic unit tests loading both `zh-Hans` and `en` bundles.
- **Trade-off:** Plain-text `.strings` files instead of Xcode's GUI String Catalog editor.

### Option B (Rejected): Xcode String Catalogs (`.xcstrings`)
- **Trade-off:** Convenient inside Xcode IDE, but pure `swift test` CLI handling of `.xcstrings` across SwiftPM library targets is fragile across Xcode versions and harder to verify deterministically in headless Linux/CI environments.

## Architecture Summary

1. **Language Resolution (`CoreDomain/Localization/AppLanguage.swift`)**
   - `AppLanguage` enum (`zhHans`, `en`) with `AppLanguage.current` inspecting `Bundle.main.preferredLocalizations.first` (falling back to `Locale.preferredLanguages.first`, defaulting to `.zhHans` when language prefix is `zh`, else `.en`).
   - Testable `AppLanguage.resolve(preferredLocalizations:)` pure helper so unit tests can assert both languages deterministically without mutating process locale.
   - Per-module `L10n` helper (`CoreDomainL10n`, `HealthBridgeL10n`, `AppUIL10n`) wrapping `NSLocalizedString` against `Bundle.module` with optional explicit `AppLanguage` override for tests and bilingual prompt generation.

2. **Bilingual Data Catalogs (`MoveKitCatalog`)**
   - `Exercise`: `localizedName(for:)` returns `nameEn` in `.en` (fallback `nameZh`) and `nameZh` in `.zhHans` (fallback `nameEn`).
   - `ExerciseDescriptionCatalog`: loads `en.json` (`slug -> description`) from `MoveKitCatalog` bundle; UI displays English description in `.en` and `exercise.descriptionZh` in `.zhHans`.
   - `FoodLocalizationCatalog`: loads `foods_en.json` (`seed-food-* -> { name, category, defaultServingLabel }`) from `MoveKitCatalog` bundle; custom user foods (`isCustom == true`) display their user-entered text unchanged. Food search matches both localized and original names.
   - `StarterTemplateLocalization`: maps `starter-full-body`, `starter-upper-lower`, `starter-ppl` to English titles/notes when the stored template still matches the seeded starter ID and default Chinese text (so user-renamed templates preserve user edits).

3. **AI Coach Prompts (`CoreDomain/Models/AICoachModels.swift`)**
   - `AICoachPromptBuilder` accepts `language: AppLanguage = .current` and builds either Chinese or English system/user prompts, instructing the model to reply strictly in the active language while keeping the JSON schema keys identical.

4. **UI, Watch, App & Settings (`AppUI`, `App`, `WatchApp`)**
   - Replace all hardcoded Chinese user-facing strings with localized keys.
   - Add a **Language / 语言** row in `SettingsView` showing the current language name and opening `UIApplication.openSettingsURLString` on iOS.
   - Add `InfoPlist.strings` (`zh-Hans.lproj`, `en.lproj`) for `App` (`NSMotionUsageDescription`, `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, `CFBundleDisplayName`) and `WatchApp` (`CFBundleDisplayName`).
   - Update `project.yml` with `knownRegions: [zh-Hans, en]` and `developmentRegion: zh-Hans`.

5. **Verification**
   - Add `scripts/check_l10n.py` to validate `.strings` syntax, 100% key parity between `zh-Hans.lproj` and `en.lproj` across all modules, format specifier parity (`%@`, `%d`, `%.1f`, etc.), JSON integrity for all 697 exercises and 167 foods, and zero remaining hardcoded Chinese UI strings in Swift sources.
   - Add Swift Testing tests for `AppLanguage`, `MuscleGroup.localizedName`, `AICoachPromptBuilder` (both languages), `ExerciseDescriptionCatalog` (697 entries), `FoodLocalizationCatalog` (167 entries), and `StarterTemplateLocalization`.
   - Push branch and verify GitHub Actions `macos-15` CI (`./scripts/test.sh`) passes completely.
