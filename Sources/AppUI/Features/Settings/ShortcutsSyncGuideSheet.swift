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

    private static var sampleURLTemplate: String {
        L10n.t("shortcuts.guide.sample_url")
    }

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

                Section(L10n.t("shortcuts.guide.how_section")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.t("shortcuts.guide.how_intro"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L10n.t("shortcuts.guide.step_1"))
                            .font(.caption)
                        Text(L10n.t("shortcuts.guide.step_2"))
                            .font(.caption)
                        Text(L10n.t("shortcuts.guide.step_3"))
                            .font(.caption)
                    }
                    .padding(.vertical, 4)
                }

                Section(L10n.t("shortcuts.guide.template_section")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.t("shortcuts.guide.url_format_title"))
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
                        feedbackMessage = L10n.t("shortcuts.guide.copied_feedback")
                    } label: {
                        Label(L10n.t("shortcuts.guide.copy_button"), systemImage: "doc.on.doc")
                    }

                    Button {
                        if let url = URL(string: Self.sampleURLTemplate),
                           let result = store.handleIncomingURL(url) {
                            feedbackIsError = false
                            feedbackMessage = L10n.f("shortcuts.guide.sample_success", result.localizedSummary())
                        } else {
                            feedbackIsError = true
                            feedbackMessage = L10n.t("shortcuts.guide.sample_failed")
                        }
                    } label: {
                        Label(L10n.t("shortcuts.guide.sample_button"), systemImage: "play.circle.fill")
                            .foregroundStyle(AppTheme.coralAccent)
                    }
                }

                Section(L10n.t("shortcuts.guide.paste_section")) {
                    TextEditor(text: $pasteInput)
                        .frame(minHeight: 88)
                        .font(.caption.monospaced())
                    Button(L10n.t("shortcuts.guide.parse_button")) {
                        do {
                            let result = try store.importShortcutsText(pasteInput)
                            feedbackIsError = false
                            feedbackMessage = result.localizedSummary()
                            pasteInput = ""
                        } catch {
                            feedbackIsError = true
                            feedbackMessage = L10n.t("shortcuts.guide.parse_failed")
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.coralAccent)
                }

                Section(L10n.t("shortcuts.guide.upgrade_section")) {
                    Text(L10n.t("shortcuts.guide.upgrade_body"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L10n.t("shortcuts.guide.title"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("common.done")) { dismiss() }
                }
            }
        }
    }
}
