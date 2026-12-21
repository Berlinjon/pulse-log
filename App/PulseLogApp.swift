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
                        Text("数据库初始化失败")
                            .font(.headline)
                        Text(startupError)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                } else {
                    ProgressView("正在加载 697 个中文动作库...")
                }
            }
            .task {
                guard store == nil && startupError == nil else { return }
                do {
                    let dbURL = try Self.defaultDatabaseURL()
                    let db = try AppDatabase.open(atPath: dbURL.path)
                    #if canImport(HealthKit) && os(iOS)
                    let healthSource: any HealthDataSourceProtocol = HealthKitAdapter(database: db)
                    #else
                    let healthSource: any HealthDataSourceProtocol = NoOpHealthDataSource()
                    #endif
                    let appStore = try AppStore(
                        database: db,
                        healthDataSource: healthSource,
                        mediaProvider: VectorAnatomyMediaProvider()
                    )
                    try appStore.bootstrapCatalogIfNeeded()
                    self.store = appStore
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
