import SwiftUI
import CoreDomain
#if canImport(UIKit)
import UIKit
#endif

public struct ShortcutsSyncGuideSheet: View {
    @Bindable public var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var pasteInput: String = ""
    @State private var feedbackMessage: String?
    @State private var feedbackIsError: Bool = false

    private static let sampleURLTemplate =
        "pulselog://sync?sleep_min=450&deep_min=95&core_min=250&rem_min=105&weight_kg=70.5&workout=游泳&duration_min=45&distance_m=1500&kcal=380"

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let feedbackMessage {
                    Section {
                        Text(feedbackMessage)
                            .font(.subheadline)
                            .foregroundStyle(feedbackIsError ? AppTheme.coralAccent : AppTheme.nutritionGreen)
                    }
                }

                Section("免费 Apple ID 如何同步睡眠与游泳？") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("苹果仅允许付费开发者账号直连 HealthKit，但 iPhone 自带的「快捷指令」天然拥有读取 Apple Health（游泳、慢跑、睡眠、体重）的权限。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("1. 打开 iPhone「快捷指令」App → 新建快捷指令")
                            .font(.caption)
                        Text("2. 添加「查找健康样本」（选择睡眠分析 / 体能训练 / 体重）")
                            .font(.caption)
                        Text("3. 添加「打开 URL」，填入下方 pulselog://sync?... 格式（支持设成每日起床自动运行）")
                            .font(.caption)
                    }
                    .padding(.vertical, 4)
                }

                Section("快速体验与模板") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("URL 协议格式（支持游泳/慢跑/骑行/睡眠/体重）")
                            .font(.caption.weight(.semibold))
                        Text(Self.sampleURLTemplate)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    Button {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = Self.sampleURLTemplate
                        #endif
                        feedbackIsError = false
                        feedbackMessage = "已复制快捷指令 URL 模板，可直接粘贴到「快捷指令 → 打开 URL」"
                    } label: {
                        Label("复制快捷指令 URL 模板", systemImage: "doc.on.doc")
                    }

                    Button {
                        if let url = URL(string: Self.sampleURLTemplate),
                           let result = store.handleIncomingURL(url) {
                            feedbackIsError = false
                            feedbackMessage = "试跑成功：\(result.zhSummary)"
                        } else {
                            feedbackIsError = true
                            feedbackMessage = "示例导入失败"
                        }
                    } label: {
                        Label("一键试跑示例导入（昨晚睡眠 + 游泳 1500m）", systemImage: "play.circle.fill")
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                }

                Section("手动粘贴快捷指令链接或 JSON") {
                    TextEditor(text: $pasteInput)
                        .frame(minHeight: 88)
                        .font(.caption.monospaced())
                    Button("解析并导入") {
                        do {
                            let result = try store.importShortcutsText(pasteInput)
                            feedbackIsError = false
                            feedbackMessage = result.zhSummary
                            pasteInput = ""
                        } catch {
                            feedbackIsError = true
                            feedbackMessage = "格式无法识别，请粘贴 pulselog://sync?... 链接或 JSON"
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.coralAccent)
                }

                Section("关于未来升级付费开发者账号") {
                    Text("所有通过运动协处理器与快捷指令导入的数据均写入本地标准 SQLite 表。日后购买 $99 Apple Developer 账号后，只需在 Xcode 切回 HealthKit 权限配置即可无缝直连 Apple Health，历史数据 100% 保留。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("iOS 快捷指令同步")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
