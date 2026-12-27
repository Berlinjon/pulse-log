import Testing
import Foundation
@testable import CoreDomain

@Suite("AppLanguage Resolution")
struct AppLanguageTests {
    @Test("Resolves Chinese locale variants to zhHans")
    func resolvesChineseVariants() {
        #expect(AppLanguage.resolve(preferredLocalizations: ["zh-Hans-CN"]) == .zhHans)
        #expect(AppLanguage.resolve(preferredLocalizations: ["zh-Hans"]) == .zhHans)
        #expect(AppLanguage.resolve(preferredLocalizations: ["zh-Hant-TW"]) == .zhHans)
        #expect(AppLanguage.resolve(preferredLocalizations: ["zh_CN"]) == .zhHans)
        #expect(AppLanguage.resolve(preferredLocalizations: ["zh"]) == .zhHans)
    }

    @Test("Resolves English and other locales to en")
    func resolvesEnglishAndOtherLocales() {
        #expect(AppLanguage.resolve(preferredLocalizations: ["en-US"]) == .en)
        #expect(AppLanguage.resolve(preferredLocalizations: ["en-GB"]) == .en)
        #expect(AppLanguage.resolve(preferredLocalizations: ["en"]) == .en)
        #expect(AppLanguage.resolve(preferredLocalizations: ["ja-JP"]) == .en)
        #expect(AppLanguage.resolve(preferredLocalizations: ["fr-FR", "zh-Hans"]) == .en)
    }

    @Test("Falls back to zhHans when preferredLocalizations is empty")
    func fallsBackToZhHansWhenEmpty() {
        #expect(AppLanguage.resolve(preferredLocalizations: []) == .zhHans)
        #expect(AppLanguage.resolve(preferredLocalizations: ["   ", ""]) == .zhHans)
    }

    @Test("Native display names match expected labels")
    func nativeDisplayNames() {
        #expect(AppLanguage.zhHans.nativeDisplayName == "简体中文")
        #expect(AppLanguage.en.nativeDisplayName == "English")
    }
}
