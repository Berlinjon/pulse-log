import SwiftUI
import UniformTypeIdentifiers
import CoreDomain
#if canImport(UIKit)
import UIKit
#endif

public struct SettingsView: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var kcalTarget: Int = 2000
    @State private var waterTarget: Int = 2000
    @State private var sleepMinutesTarget: Int = 450
    @State private var restSeconds: Int = 90
    @State private var targetWeightText: String = ""
    @AppStorage("pulselog.preferred3DModelSex") private var preferred3DModelSex: String = "male"

    @State private var aiConfig: AICoachConfiguration = AICoachConfigStore.load()
    @State private var aiAPIKey: String = AICoachKeychainStore.loadAPIKey()
    @State private var isTestingAI: Bool = false
    @State private var aiTestResult: String?
    @State private var aiTestSucceeded: Bool = false

    @State private var showOnboardingSheet = false
    @State private var showShortcutsGuide = false
    @State private var showSQLiteImporter = false
    @State private var pendingRestoreURL: URL?
    @State private var showRestoreConfirmAlert = false
    @State private var statusBanner: String?

    @State private var exportDocument: BinaryBackupDocument?
    @State private var exportContentType: UTType = .data
    @State private var exportDefaultFilename: String = "pulselog-backup.sqlite"
    @State private var isExportingFile = false

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let banner = statusBanner {
                    Section {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(AppTheme.nutritionGreen)
                    }
                }

                Section {
                    Button {
                        #if canImport(UIKit)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                        #endif
                    } label: {
                        HStack {
                            Label(L10n.t("settings.language.row"), systemImage: "globe")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(AppLanguage.current.nativeDisplayName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } header: {
                    Text(L10n.t("settings.language.section"))
                } footer: {
                    Text(L10n.t("settings.language.footer"))
                }

                Section(L10n.t("settings.targets.section")) {
                    Stepper(L10n.f("settings.targets.kcal", kcalTarget), value: $kcalTarget, in: 1200...5000, step: 50)
                    Stepper(L10n.f("settings.targets.water", waterTarget), value: $waterTarget, in: 800...5000, step: 100)
                    Stepper(L10n.f("settings.targets.sleep", Double(sleepMinutesTarget) / 60.0), value: $sleepMinutesTarget, in: 240...720, step: 15)
                    Stepper(L10n.f("settings.targets.rest", restSeconds), value: $restSeconds, in: 30...300, step: 15)
                    HStack {
                        Text(L10n.t("settings.targets.target_weight"))
                        Spacer()
                        TextField(L10n.t("common.optional"), text: $targetWeightText)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    Button(L10n.t("settings.targets.save")) {
                        var updated = store.userProfile
                        updated.dailyKcalTarget = kcalTarget
                        updated.dailyWaterMlTarget = waterTarget
                        updated.dailySleepMinTarget = sleepMinutesTarget
                        updated.defaultRestSec = restSeconds
                        updated.targetWeightKg = Double(targetWeightText.trimmingCharacters(in: .whitespaces))
                        try? store.updateProfile(updated)
                        statusBanner = L10n.t("settings.targets.saved_banner")
                    }
                    .foregroundStyle(AppTheme.coralAccent)

                    Button(L10n.t("settings.targets.recalculate_tdee")) {
                        showOnboardingSheet = true
                    }
                }

                Section(L10n.t("settings.3d.section")) {
                    Picker(L10n.t("settings.3d.default_model"), selection: $preferred3DModelSex) {
                        Text(L10n.t("settings.3d.male")).tag("male")
                        Text(L10n.t("settings.3d.female")).tag("female")
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle(L10n.t("settings.ai.enable_toggle"), isOn: $aiConfig.isEnabled)
                        .tint(AppTheme.coralAccent)
                        .onChange(of: aiConfig.isEnabled) { _, _ in
                            AICoachConfigStore.save(aiConfig)
                        }

                    if aiConfig.isEnabled {
                        Picker(L10n.t("settings.ai.provider"), selection: $aiConfig.preset) {
                            ForEach(AICoachPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .onChange(of: aiConfig.preset) { _, next in
                            if next != .custom {
                                aiConfig.baseURL = next.defaultBaseURL
                                aiConfig.model = next.defaultModel
                            }
                            AICoachConfigStore.save(aiConfig)
                        }

                        HStack {
                            Text("Base URL")
                            Spacer()
                            TextField("https://api.deepseek.com/v1", text: $aiConfig.baseURL)
                                .multilineTextAlignment(.trailing)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .onChange(of: aiConfig.baseURL) { _, _ in
                                    AICoachConfigStore.save(aiConfig)
                                }
                        }

                        HStack {
                            Text(L10n.t("settings.ai.model_name"))
                            Spacer()
                            TextField("deepseek-chat", text: $aiConfig.model)
                                .multilineTextAlignment(.trailing)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .onChange(of: aiConfig.model) { _, _ in
                                    AICoachConfigStore.save(aiConfig)
                                }
                        }

                        if aiConfig.preset.requiresAPIKey {
                            HStack {
                                Text("API Key")
                                Spacer()
                                SecureField(L10n.t("settings.ai.keychain_placeholder"), text: $aiAPIKey)
                                    .multilineTextAlignment(.trailing)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .autocorrectionDisabled()
                                    .onChange(of: aiAPIKey) { _, next in
                                        AICoachKeychainStore.saveAPIKey(next)
                                    }
                            }
                        }

                        Button {
                            Task { await testAIConnection() }
                        } label: {
                            HStack {
                                Text(isTestingAI ? L10n.t("settings.ai.testing") : L10n.t("settings.ai.test_connection"))
                                Spacer()
                                if isTestingAI {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isTestingAI)
                        .foregroundStyle(AppTheme.coralAccent)

                        if let aiTestResult {
                            Text(aiTestResult)
                                .font(.caption)
                                .foregroundStyle(aiTestSucceeded ? AppTheme.nutritionGreen : AppTheme.coralAccent)
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text(L10n.t("settings.ai.section_header"))
                        Text("NEW")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                } footer: {
                    Text(L10n.t("settings.ai.section_footer"))
                }

                Section(L10n.t("settings.health.section")) {
                    HStack {
                        Text(L10n.t("settings.health.current_mode"))
                        Spacer()
                        Text(store.healthDataSource.providerDisplayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(L10n.t("settings.health.status"))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(store.healthSyncStatusText)
                                .font(.caption)
                                .foregroundStyle(store.isMotionPermissionDenied || store.healthSyncDidFail ? AppTheme.coralAccent : .secondary)
                                .multilineTextAlignment(.trailing)
                            if let timeText = store.lastHealthSyncFormatted {
                                Text(L10n.f("settings.health.last_sync", timeText))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        Task {
                            await store.connectAndSyncHealthKit()
                            statusBanner = store.healthSyncStatusText
                        }
                    } label: {
                        HStack {
                            Text(store.isSyncingHealth ? L10n.t("settings.health.syncing") : L10n.t("settings.health.sync_button"))
                            Spacer()
                            if store.isSyncingHealth {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(store.isSyncingHealth)
                    if store.isMotionPermissionDenied {
                        Button {
                            #if canImport(UIKit)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                            #endif
                        } label: {
                            Label(L10n.t("settings.health.open_motion_settings"), systemImage: "gearshape.fill")
                                .foregroundStyle(AppTheme.coralAccent)
                        }
                    }
                    Button(L10n.t("settings.health.shortcuts_button")) {
                        showShortcutsGuide = true
                    }
                    .foregroundStyle(AppTheme.coralAccent)
                }

                Section(L10n.t("settings.backup.section")) {
                    Button(L10n.t("settings.backup.export_sqlite")) {
                        prepareSQLiteExport()
                    }
                    Button(L10n.t("settings.backup.restore_sqlite"), role: .destructive) {
                        showSQLiteImporter = true
                    }
                    Button(L10n.t("settings.backup.export_json")) {
                        prepareJSONExport()
                    }
                }

                Section(L10n.t("settings.about.section")) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 6) {
                            Text("Pulse Log")
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.t("app.subtitle"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Self.appVersionLabel) · ✨ AI")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.coralAccent.opacity(0.14))
                                .foregroundStyle(AppTheme.coralAccent)
                                .clipShape(Capsule())
                        }
                        Text(AppStore.moveKitAttributionNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(AppStore.muscleMapAttributionNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L10n.t("settings.about.3d_license"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(L10n.t("settings.about.food_license"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(L10n.t("settings.title"))
            .onAppear {
                syncFieldsFromProfile()
            }
            .onChange(of: store.userProfile) { _, _ in
                syncFieldsFromProfile()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.done")) { dismiss() }
                }
            }
            .sheet(isPresented: $showOnboardingSheet) {
                OnboardingTargetsSheet(store: store)
            }
            .sheet(isPresented: $showShortcutsGuide) {
                ShortcutsSyncGuideSheet(store: store)
            }
            .fileExporter(
                isPresented: $isExportingFile,
                document: exportDocument,
                contentType: exportContentType,
                defaultFilename: exportDefaultFilename
            ) { result in
                switch result {
                case .success:
                    statusBanner = L10n.f("settings.backup.export_success", exportDefaultFilename)
                case let .failure(error):
                    statusBanner = L10n.f("settings.backup.export_failed", error.localizedDescription)
                }
            }
            .fileImporter(
                isPresented: $showSQLiteImporter,
                allowedContentTypes: [.data, .database],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let stagedURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("pulselog-restore-\(UUID().uuidString).sqlite")
                    do {
                        if let previous = pendingRestoreURL {
                            try? FileManager.default.removeItem(at: previous)
                        }
                        try FileManager.default.copyItem(at: url, to: stagedURL)
                        pendingRestoreURL = stagedURL
                        showRestoreConfirmAlert = true
                    } catch {
                        statusBanner = L10n.f("settings.backup.read_backup_failed", error.localizedDescription)
                    }
                case let .failure(error):
                    statusBanner = L10n.f("settings.backup.read_file_failed", error.localizedDescription)
                }
            }
            .alert(L10n.t("settings.backup.restore_confirm_title"), isPresented: $showRestoreConfirmAlert) {
                Button(L10n.t("settings.backup.restore_confirm_action"), role: .destructive) {
                    guard let stagedURL = pendingRestoreURL else { return }
                    pendingRestoreURL = nil
                    defer { try? FileManager.default.removeItem(at: stagedURL) }
                    do {
                        try store.restoreBackup(from: stagedURL)
                        syncFieldsFromProfile()
                        statusBanner = L10n.t("settings.backup.restore_success")
                    } catch {
                        statusBanner = L10n.f("settings.backup.restore_failed", "\(error)")
                    }
                }
                Button(L10n.t("common.cancel"), role: .cancel) {
                    if let stagedURL = pendingRestoreURL {
                        try? FileManager.default.removeItem(at: stagedURL)
                        pendingRestoreURL = nil
                    }
                }
            } message: {
                Text(L10n.t("settings.backup.restore_confirm_message"))
            }
        }
    }

    private static var appVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "4"
        return "v\(short) (\(build))"
    }

    private func syncFieldsFromProfile() {
        kcalTarget = store.userProfile.dailyKcalTarget
        waterTarget = store.userProfile.dailyWaterMlTarget
        sleepMinutesTarget = store.userProfile.dailySleepMinTarget
        restSeconds = store.userProfile.defaultRestSec
        targetWeightText = store.userProfile.targetWeightKg.map { String(format: "%.1f", $0) } ?? ""
    }

    private func prepareSQLiteExport() {
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pulselog-export-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        do {
            try store.exportSQLiteBackup(to: tmpURL)
            let data = try Data(contentsOf: tmpURL)
            exportDocument = BinaryBackupDocument(data: data)
            exportContentType = .data
            exportDefaultFilename = "pulselog-\(DateKey.from(Date())).sqlite"
            isExportingFile = true
        } catch {
            statusBanner = L10n.f("settings.backup.sqlite_failed", "\(error)")
        }
    }

    private func prepareJSONExport() {
        do {
            let data = try store.exportJSONArchive()
            exportDocument = BinaryBackupDocument(data: data)
            exportContentType = .json
            exportDefaultFilename = "pulselog-\(DateKey.from(Date())).json"
            isExportingFile = true
        } catch {
            statusBanner = L10n.f("settings.backup.json_failed", "\(error)")
        }
    }

    private func testAIConnection() async {
        AICoachConfigStore.save(aiConfig)
        AICoachKeychainStore.saveAPIKey(aiAPIKey)
        isTestingAI = true
        aiTestResult = nil
        aiTestSucceeded = false
        defer { isTestingAI = false }
        let client = OpenAICompatibleAICoachClient()
        do {
            let reply = try await client.testConnection(config: aiConfig, apiKey: aiAPIKey)
            aiTestSucceeded = true
            aiTestResult = L10n.f("settings.ai.test_success", reply)
            Haptics.success()
        } catch {
            aiTestSucceeded = false
            aiTestResult = error.localizedDescription
        }
    }
}

public struct BinaryBackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.data, .json] }
    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
