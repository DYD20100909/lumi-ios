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
}

func L10n(_ key: String) -> String {
    NSLocalizedString(key, tableName: nil, bundle: LumiLocalization.bundle, value: key, comment: "")
}

func L10nFormat(_ key: String, _ arguments: CVarArg...) -> String {
    let format = L10n(key)
    return String(format: format, locale: Locale(identifier: LumiLocalization.current.localeIdentifier), arguments: arguments)
}
