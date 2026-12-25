import Foundation

/// The widget and the host app must agree on the exact same URL. Keeping the
/// route in LumiShared prevents a widget-side typo from silently breaking the
/// "tap a widget to choose a day" path after a future rename.
enum LumiDeepLink {
    static let widgetPickerScheme = "lumi"
    static let widgetPickerHost = "widget-pick"
    static let widgetPickerURLString = "lumi://widget-pick"

    static var widgetPickerURL: URL {
        guard let url = URL(string: widgetPickerURLString) else {
            preconditionFailure("Invalid in-app widget picker URL")
        }
        return url
    }

    static func isWidgetPicker(_ url: URL) -> Bool {
        url.scheme?.lowercased() == widgetPickerScheme
            && url.host?.lowercased() == widgetPickerHost
    }
}
