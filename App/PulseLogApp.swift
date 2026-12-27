import SwiftUI
import CoreDomain
import LocalDatabase
import MoveKitCatalog
import HealthBridge
import AppUI

@main
struct PulseLogApp: App {
    @State private var store: AppStore?
    @State private var startupError: String?
    @State private var pendingIncomingURL: URL?

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    RootTabView(store: store)
                } else if let startupError {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(AppTheme.coralAccent)
                        Text(localizedString("app.startup.db_error", bundle: .main))
                            .font(.headline)
                        Text(startupError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 10) {
                        Text("Pulse Log")
                            .font(.title2.bold())
                        Text(localizedString("app.startup.subtitle", bundle: .main))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ProgressView(localizedString("app.startup.loading_catalog", bundle: .main))
                            .padding(.top, 8)
                    }
                }
            }
            .onOpenURL { url in
                if let store {
                    _ = store.handleIncomingURL(url)
                } else {
                    pendingIncomingURL = url
                }
            }
            .task {
                guard store == nil && startupError == nil else { return }
                do {
                    let dbURL = try Self.defaultDatabaseURL()
                    let db = try AppDatabase.open(atPath: dbURL.path)
                    // Paid Apple Developer Program ($99/yr): switch CODE_SIGN_ENTITLEMENTS back to
                    // App/PulseLog.entitlements and add ENABLE_HEALTHKIT to SWIFT_ACTIVE_COMPILATION_CONDITIONS.
                    #if canImport(HealthKit) && os(iOS) && ENABLE_HEALTHKIT
                    let healthSource: any HealthDataSourceProtocol = HealthKitAdapter(database: db)
                    #elseif canImport(CoreMotion) && os(iOS)
                    let healthSource: any HealthDataSourceProtocol = CoreMotionAdapter(database: db)
                    #else
                    let healthSource: any HealthDataSourceProtocol = NoOpHealthDataSource()
                    #endif
                    let mediaProvider: any ExerciseMediaProvider
                    if let folderURL = Bundle.main.url(forResource: "Exercise3DData", withExtension: nil) {
                        mediaProvider = Bundled3DExerciseMediaProvider(dataFolderURL: folderURL)
                    } else {
                        mediaProvider = VectorAnatomyMediaProvider()
                    }
                    let appStore = try AppStore(
                        database: db,
                        healthDataSource: healthSource,
                        mediaProvider: mediaProvider
                    )
                    try appStore.bootstrapCatalogIfNeeded()
                    self.store = appStore
                    #if os(iOS) && canImport(WatchConnectivity)
                    PhoneWatchBridge.shared.attach(store: appStore)
                    #endif
                    if let pending = pendingIncomingURL {
                        pendingIncomingURL = nil
                        _ = appStore.handleIncomingURL(pending)
                    }
                    await appStore.refreshPedometerIfAvailable()
                } catch {
                    self.startupError = String(describing: error)
                }
            }
        }
    }

    private static func defaultDatabaseURL() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = appSupport.appendingPathComponent("PulseLog", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("pulselog.sqlite")
    }
}
