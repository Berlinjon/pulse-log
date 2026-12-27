import Foundation

/// Supported application languages resolved natively from the iOS/watchOS system or per-app language setting.
public enum AppLanguage: String, Sendable, Equatable, CaseIterable, Codable {
    case zhHans = "zh-Hans"
    case en = "en"

    /// Native display name of the language shown in Settings.
    public var nativeDisplayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    /// Resolves the active app language from the current process's preferred localizations.
    public static var current: AppLanguage {
        let preferred = Bundle.main.preferredLocalizations
        if !preferred.isEmpty {
            return resolve(preferredLocalizations: preferred)
        }
        return resolve(preferredLocalizations: Locale.preferredLanguages)
    }

    /// Deterministic language resolution from an ordered list of BCP-47 language identifiers.
    /// - Chinese variants (`zh`, `zh-Hans`, `zh-Hant`, `zh_CN`, etc.) resolve to `.zhHans`.
    /// - Empty input falls back to `.zhHans` (matching `defaultLocalization: "zh-Hans"`).
    /// - All other languages resolve to `.en`.
    public static func resolve(preferredLocalizations: [String]) -> AppLanguage {
        guard let first = preferredLocalizations
            .map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            .first(where: { !$0.isEmpty })
        else {
            return .zhHans
        }
        if first == "zh" || first.hasPrefix("zh-") || first.hasPrefix("zh_") {
            return .zhHans
        }
        return .en
    }

    /// Returns the `.lproj` bundle inside `baseBundle` for this language, falling back to `baseBundle`.
    public func bundle(for baseBundle: Bundle) -> Bundle {
        let candidates: [String]
        switch self {
        case .zhHans:
            candidates = ["zh-Hans", "zh_CN", "zh-CN", "Base"]
        case .en:
            candidates = ["en", "en_US", "Base"]
        }
        for name in candidates {
            if let path = baseBundle.path(forResource: name, ofType: "lproj"),
               let lprojBundle = Bundle(path: path) {
                return lprojBundle
            }
        }
        return baseBundle
    }
}

/// Looks up a localized string from `bundle` for the specified (or current) `AppLanguage`.
public func localizedString(
    _ key: String,
    bundle: Bundle,
    language: AppLanguage? = nil
) -> String {
    let resolved = language ?? AppLanguage.current
    let targetBundle = resolved.bundle(for: bundle)
    return targetBundle.localizedString(forKey: key, value: nil, table: nil)
}

/// Formats a localized string from `bundle` using printf-style format specifiers.
public func localizedFormat(
    _ key: String,
    bundle: Bundle,
    language: AppLanguage? = nil,
    _ args: CVarArg...
) -> String {
    let resolved = language ?? AppLanguage.current
    let format = localizedString(key, bundle: bundle, language: resolved)
    return String(format: format, locale: Locale(identifier: resolved.rawValue), arguments: args)
}
