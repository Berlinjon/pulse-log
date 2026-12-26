# AGENTS.md — Pulse Log (极简健身)

Local-first iOS 18+ / watchOS 11+ fitness app built with Swift 6.1, SwiftUI, RealityKit 3D exercises, SQLite, and WatchConnectivity.

## Module Architecture

- `Sources/CoreDomain`: Pure domain models, calculators, protocols, Watch sync payloads (`WatchSnapshot` / `WatchCommand`), AI Coach models/parsers. Zero UI or SQLite dependencies.
- `Sources/LocalDatabase`: Custom SQLite engine (`SQLiteEngine`), schema migrations (`AppDatabase`), repositories, atomic backup/restore (`BackupService`).
- `Sources/MoveKitCatalog`: Offline exercise/food seeders, 3D/2-frame media providers, 16-muscle SVG geometry.
- `Sources/HealthBridge`: CoreMotion, Shortcuts URL parser (`pulselog://sync`), sleep aggregation, optional HealthKit adapter.
- `Sources/AppUI`: `AppStore`, SwiftUI views, theme, countdown sound player, BYOK `OpenAICompatibleAICoachClient` + `AICoachKeychainStore`.
- `App/`: iOS entry point (`PulseLogApp`) and `PhoneWatchBridge` (`WCSessionDelegate`).
- `WatchApp/`: watchOS companion app (`PulseLogWatchApp`, `WatchSessionManager`).
- `Packages/ExercisePlayer`: Local iOS-only RealityKit 3D player package.

## Non-Negotiable Rules

1. **XcodeGen is the source of truth**: Update `project.yml` when adding targets, entitlements, or build settings. Keep `App/Resources/Exercise3DData` as a folder reference (`type: folder`).
2. **Free Personal Team by default**: Keep `App/PulseLog-Personal.entitlements` as the default entitlements file. Never add paid-only entitlements (HealthKit, CloudKit, Push) unless explicitly gated behind `ENABLE_HEALTHKIT`.
3. **Swift 6.1 & Swift Testing only**: Respect strict concurrency (`Sendable`, `@MainActor`). Write all tests using Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`), never `XCTest`.
4. **Always verify with `./scripts/test.sh`**: Run `./scripts/test.sh` (passes `--enable-swift-testing --disable-xctest`) before opening or merging a PR.
5. **Safe SQLite migrations & secret hygiene**:
   - Never modify existing `v1_initial` or `v2_birth_month` SQL in place; add a new idempotent migration to `AppDatabase.knownMigrations` and test upgrading from a legacy DB file.
   - Never persist BYOK API keys in SQLite, `UserDefaults`, or JSON backups—Keychain only (`AICoachKeychainStore`).
6. **Brand & localization**: Default localization is `zh-Hans` (`Pulse Log` / `极简健身`). Keep user-facing labels, status banners, and badges consistent in concise Chinese.
7. **Git workflow**: Use Conventional Commits (`feat(scope):`, `fix(scope):`, `chore(scope):`, `test(scope):`). Work on feature branches and open PRs rather than pushing unreviewed changes directly to `main`.
