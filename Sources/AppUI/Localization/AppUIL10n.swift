import Foundation
import CoreDomain

/// Module-local localization helper backed by `AppUI`'s SwiftPM `Bundle.module`.
enum L10n {
    static func t(_ key: String, language: AppLanguage? = nil) -> String {
        localizedString(key, bundle: .module, language: language)
    }

    static func f(_ key: String, _ args: CVarArg...) -> String {
        let resolved = AppLanguage.current
        let format = localizedString(key, bundle: .module, language: resolved)
        return String(format: format, locale: Locale(identifier: resolved.rawValue), arguments: args)
    }

    static func f(_ key: String, language: AppLanguage, _ args: CVarArg...) -> String {
        let format = localizedString(key, bundle: .module, language: language)
        return String(format: format, locale: Locale(identifier: language.rawValue), arguments: args)
    }
}
