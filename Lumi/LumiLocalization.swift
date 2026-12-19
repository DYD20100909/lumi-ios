import Foundation

/// Runtime language selection for strings that are produced in code (computed
/// properties, toasts, date helpers) rather than as SwiftUI string literals.
enum LumiLocalization {
    static var current: LumiLanguage = .zhHans

    static func bundle(for language: LumiLanguage) -> Bundle {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            return .main
        }
        return bundle
    }

    static var bundle: Bundle { bundle(for: current) }

    /// Thread-safe localization for work that runs off the main actor (such
    /// as building the photo timeline). The caller captures `language` on the
    /// main actor instead of racing on the mutable `current` value.
    static func string(_ key: String, language: LumiLanguage) -> String {
        NSLocalizedString(key, tableName: nil, bundle: bundle(for: language), value: key, comment: "")
    }

    static func format(_ key: String, language: LumiLanguage, _ arguments: CVarArg...) -> String {
        let format = string(key, language: language)
        return String(format: format, locale: Locale(identifier: language.localeIdentifier), arguments: arguments)
    }
}

func L10n(_ key: String) -> String {
    NSLocalizedString(key, tableName: nil, bundle: LumiLocalization.bundle, value: key, comment: "")
}

func L10nFormat(_ key: String, _ arguments: CVarArg...) -> String {
    let format = L10n(key)
    return String(format: format, locale: Locale(identifier: LumiLocalization.current.localeIdentifier), arguments: arguments)
}
