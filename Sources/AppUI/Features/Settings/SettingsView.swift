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
                    Picker("统计时区", selection: Binding(
                        get: { store.statsTimeZoneOption },
                        set: { next in
                            Task { await store.updateStatsTimeZone(next) }
                        }
                    )) {
                        ForEach(StatsTimeZoneOption.allCases) { option in
                            Text(option.zhDisplayName).tag(option)
                        }
                    }
                } header: {
                    Text("统计时区")
                } footer: {
                    Text("手机设在海外时区时，可固定按北京时间统计每日步数与记录。切换后立即刷新今日数据，无需重启。")
                }

                Section("每日固定目标") {
                    Stepper("热量目标：\(kcalTarget) kcal", value: $kcalTarget, in: 1200...5000, step: 50)
                    Stepper("饮水目标：\(waterTarget) ml", value: $waterTarget, in: 800...5000, step: 100)
                    Stepper("睡眠目标：\(String(format: "%.1f", Double(sleepMinutesTarget) / 60.0)) 小时", value: $sleepMinutesTarget, in: 240...720, step: 15)
                    Stepper("默认组间休息：\(restSeconds) 秒", value: $restSeconds, in: 30...300, step: 15)
                    HStack {
                        Text("目标体重 (kg)")
                        Spacer()
                        TextField("可选", text: $targetWeightText)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                    Button("保存目标设定") {
                        var updated = store.userProfile
                        updated.dailyKcalTarget = kcalTarget
                        updated.dailyWaterMlTarget = waterTarget
                        updated.dailySleepMinTarget = sleepMinutesTarget
                        updated.defaultRestSec = restSeconds
                        updated.targetWeightKg = Double(targetWeightText.trimmingCharacters(in: .whitespaces))
                        try? store.updateProfile(updated)
                        statusBanner = "已保存个人目标"
                    }
                    .foregroundStyle(AppTheme.coralAccent)

                    Button("重新通过 Mifflin-St Jeor 计算 TDEE") {
                        showOnboardingSheet = true
                    }
                }

                Section("3D 动作演示") {
                    Picker("默认 3D 人体模型", selection: $preferred3DModelSex) {
                        Text("男").tag("male")
                        Text("女").tag("female")
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle("启用 AI 教练（默认关闭）", isOn: $aiConfig.isEnabled)
                        .tint(AppTheme.coralAccent)
                        .onChange(of: aiConfig.isEnabled) { _, _ in
                            store.updateAICoachConfig(aiConfig)
                        }

                    if aiConfig.isEnabled {
                        Picker("模型服务", selection: $aiConfig.preset) {
                            ForEach(AICoachPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .onChange(of: aiConfig.preset) { _, next in
                            if next != .custom {
                                aiConfig.baseURL = next.defaultBaseURL
                                aiConfig.model = next.defaultModel
                            }
                            store.updateAICoachConfig(aiConfig)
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
                                    store.updateAICoachConfig(aiConfig)
                                }
                        }

                        HStack {
                            Text("模型名")
                            Spacer()
                            TextField("deepseek-chat", text: $aiConfig.model)
                                .multilineTextAlignment(.trailing)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .onChange(of: aiConfig.model) { _, _ in
                                    store.updateAICoachConfig(aiConfig)
                                }
                        }

                        if aiConfig.preset.requiresAPIKey {
                            HStack {
                                Text("API Key")
                                Spacer()
                                SecureField("仅保存在系统 Keychain", text: $aiAPIKey)
                                    .multilineTextAlignment(.trailing)
                                    #if os(iOS)
                                    .textInputAutocapitalization(.never)
                                    #endif
                                    .autocorrectionDisabled()
                                    .onChange(of: aiAPIKey) { _, next in
                                        store.updateAICoachAPIKey(next)
                                    }
                            }
                        }

                        Button {
                            Task { await testAIConnection() }
                        } label: {
                            HStack {
                                Text(isTestingAI ? "正在测试连接..." : "测试接口连接")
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
                                .foregroundStyle(aiTestResult.contains("成功") ? AppTheme.nutritionGreen : AppTheme.coralAccent)
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        Text("AI 教练（BYOK · OpenAI 兼容）")
                        Text("NEW")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.coralAccent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                } footer: {
                    Text("密钥仅存本机系统 Keychain，不写入 SQLite 也不随备份导出。AI 仅起草建议，确认后才会保存。")
                }

                Section("iPhone 运动与健康同步") {
                    HStack {
                        Text("当前模式")
                        Spacer()
                        Text(store.healthDataSource.providerDisplayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("状态")
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(store.healthSyncStatusText)
                                .font(.caption)
                                .foregroundStyle(store.isMotionPermissionDenied || store.healthSyncDidFail ? AppTheme.coralAccent : .secondary)
                                .multilineTextAlignment(.trailing)
                            if let timeText = store.lastHealthSyncFormatted {
                                Text("上次同步 \(timeText)")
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
                            Text(store.isSyncingHealth ? "正在同步 iPhone 运动数据..." : "同步 iPhone 运动数据（步数 / 慢跑 / 骑行）")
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
                            Label("前往系统设置开启「运动与健身」权限", systemImage: "gearshape.fill")
                                .foregroundStyle(AppTheme.coralAccent)
                        }
                    }
                    Button("配置 iOS 快捷指令同步（睡眠 / 游泳 / 体能训练）") {
                        showShortcutsGuide = true
                    }
                    .foregroundStyle(AppTheme.coralAccent)
                }

                Section("数据主权（Local-First SQLite）") {
                    Button("导出完整 SQLite 数据库备份 (.sqlite)") {
                        prepareSQLiteExport()
                    }
                    Button("从 .sqlite 备份恢复（原子替换）", role: .destructive) {
                        showSQLiteImporter = true
                    }
                    Button("导出人类可读 JSON 归档 (.json)") {
                        prepareJSONExport()
                    }
                }

                Section("关于与开源致谢") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center, spacing: 6) {
                            Text("Pulse Log")
                                .font(.subheadline.weight(.semibold))
                            Text("极简健身")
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
                        Text("3D 动作播放器与人体动画数据采用 MIT 许可证（Copyright © 2026 Mustafa Cihat Aykaş）；部分 3D 健身器械模型来自 gym3d，采用 MIT 许可证（Copyright © 2026 devteamdrew）。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("内置中式与健身基础食物营养数据整理自 USDA FoodData Central (CC0) 及公开基础营养参考值。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("设置与数据")
            .onAppear {
                syncFieldsFromProfile()
            }
            .onChange(of: store.userProfile) { _, _ in
                syncFieldsFromProfile()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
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
                    statusBanner = "导出成功：\(exportDefaultFilename)"
                case let .failure(error):
                    statusBanner = "导出失败：\(error.localizedDescription)"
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
                        statusBanner = "读取备份文件失败：\(error.localizedDescription)"
                    }
                case let .failure(error):
                    statusBanner = "读取文件失败：\(error.localizedDescription)"
                }
            }
            .alert("确认恢复 SQLite 备份？", isPresented: $showRestoreConfirmAlert) {
                Button("确认替换恢复", role: .destructive) {
                    guard let stagedURL = pendingRestoreURL else { return }
                    pendingRestoreURL = nil
                    defer { try? FileManager.default.removeItem(at: stagedURL) }
                    do {
                        try store.restoreBackup(from: stagedURL)
                        syncFieldsFromProfile()
                        statusBanner = "已安全校验并恢复 SQLite 备份"
                    } catch {
                        statusBanner = "备份文件校验失败，现有数据未被修改：\(error)"
                    }
                }
                Button("取消", role: .cancel) {
                    if let stagedURL = pendingRestoreURL {
                        try? FileManager.default.removeItem(at: stagedURL)
                        pendingRestoreURL = nil
                    }
                }
            } message: {
                Text("将对备份文件执行完整性校验并原子替换当前全部本地数据，此操作不可撤销。")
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
            exportDefaultFilename = "pulselog-\(store.todayDateKey).sqlite"
            isExportingFile = true
        } catch {
            statusBanner = "SQLite 备份失败：\(error)"
        }
    }

    private func prepareJSONExport() {
        do {
            let data = try store.exportJSONArchive()
            exportDocument = BinaryBackupDocument(data: data)
            exportContentType = .json
            exportDefaultFilename = "pulselog-\(store.todayDateKey).json"
            isExportingFile = true
        } catch {
            statusBanner = "JSON 导出失败：\(error)"
        }
    }

    private func testAIConnection() async {
        store.updateAICoachConfig(aiConfig)
        store.updateAICoachAPIKey(aiAPIKey)
        isTestingAI = true
        aiTestResult = nil
        defer { isTestingAI = false }
        let client = OpenAICompatibleAICoachClient()
        do {
            let reply = try await client.testConnection(config: aiConfig, apiKey: aiAPIKey)
            aiTestResult = "连接成功：\(reply)"
            Haptics.success()
        } catch {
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
