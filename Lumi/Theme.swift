import SwiftUI
import UIKit
import AudioToolbox

// MARK: - Motion tokens

/// One shared motion vocabulary, adapted from Emil Kowalski's animation
/// principles: quick press feedback, short ease-out-style entrances for
/// occasional surfaces, no bounce on routine controls, and longer springs
/// reserved for rare celebration/drag gestures.
enum LumiMotion {
    static let press = Animation.snappy(duration: 0.16, extraBounce: 0)
    static let quick = Animation.snappy(duration: 0.2, extraBounce: 0)
    static let tab = Animation.snappy(duration: 0.24, extraBounce: 0)
    static let toastIn = Animation.snappy(duration: 0.26, extraBounce: 0)
    static let toastOut = Animation.smooth(duration: 0.18)
    static let modal = Animation.smooth(duration: 0.28)
    static let numeric = Animation.smooth(duration: 0.28)
    static let numericFast = Animation.smooth(duration: 0.2)
}

// MARK: - Layout tokens

enum LumiLayout {
    /// The floating glass tab bar is an overlay, so every root tab and every
    /// page pushed inside the Tools navigation stack must reserve the same
    /// bottom runway. 132pt covers the bar (~90pt) + bottom safe area (34pt)
    /// + a small breathing gap, leaving the last card fully readable above it.
    static let tabContentBottomClearance: CGFloat = 132

    /// Sleep records end with a multi-line note. Give that final card a little
    /// more runway than the generic pages so scrolling to the end always puts
    /// the last note above the floating tab bar, including while a long list
    /// is settling after a drag.
    static let sleepScrollBottomClearance: CGFloat = tabContentBottomClearance + 28
}

// MARK: - Palette

enum LumiTheme {
    static let accentDefaultsKey = "LumiAccentHex"
    static let defaultAccentHex = "#DB6382"
    private static var cachedAccentHex = defaultAccentHex
    private static var cachedAccentColor = Color(red: 0.8588235294, green: 0.3882352941, blue: 0.5098039216)
    private static var cachedWarmColor = Color(red: 0.888, green: 0.585, blue: 0.656)
    private static var cachedVioletColor = Color(red: 0.765, green: 0.432, blue: 0.592)
    private static var cachedAccentSolidColor = Color(red: 0.775, green: 0.3, blue: 0.42)
    private static var cachedWarmSolidColor = Color(red: 0.8, green: 0.5, blue: 0.55)
    private static var cachedAccentForegroundColor = Color(red: 0.67, green: 0.24, blue: 0.36)

    static func parseHex(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let number = Int(cleaned, radix: 16) else { return nil }
        return (
            Double((number >> 16) & 0xFF) / 255.0,
            Double((number >> 8) & 0xFF) / 255.0,
            Double(number & 0xFF) / 255.0
        )
    }

    static func setAccentHex(_ hex: String) {
        let value = hex.isEmpty ? defaultAccentHex : hex
        // state.didSet calls this on every tiny change (timer finish, todo
        // checkbox, toasts). Skip rebuilding the whole semantic palette and
        // writing defaults when the accent did not actually change.
        guard value != cachedAccentHex else { return }
        cachedAccentHex = value
        UserDefaults.standard.set(value, forKey: accentDefaultsKey)
        rebuildAccentCache()
    }

    static var accentHex: String {
        cachedAccentHex
    }

    static var accent: Color { cachedAccentColor }
    /// Accent used for readable text, icons and selection marks. On a white
    /// card it darkens toward WCAG AA; on a dark card it lightens. Decorative
    /// fills and gradients keep using `accent` above.
    static var accentForeground: Color { cachedAccentForegroundColor }
    static var accentWarm: Color { cachedWarmColor }
    static var accentViolet: Color { cachedVioletColor }

    private static func relativeLuminance(_ value: (r: Double, g: Double, b: Double)) -> Double {
        func channel(_ component: Double) -> Double {
            component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(value.r) + 0.7152 * channel(value.g) + 0.0722 * channel(value.b)
    }

    /// Filled buttons keep white text legible even when a light accent such as
    /// mint or lemon is selected: darken only as much as WCAG AA requires.
    private static func contrastRatio(_ a: (r: Double, g: Double, b: Double), _ b: (r: Double, g: Double, b: Double)) -> Double {
        let la = relativeLuminance(a), lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Move a colour toward black or white until it reaches 4.5:1 against the
    /// supplied background. This is the small accent-text equivalent of
    /// `legibleSolid` (which keeps white text on a solid fill readable).
    private static func legibleRGB(
        _ source: (r: Double, g: Double, b: Double),
        background: (r: Double, g: Double, b: Double),
        towardWhite: Bool
    ) -> (r: Double, g: Double, b: Double) {
        var value = source
        for _ in 0..<32 {
            if contrastRatio(value, background) >= 4.5 { break }
            if towardWhite {
                value.r += (1 - value.r) * 0.08
                value.g += (1 - value.g) * 0.08
                value.b += (1 - value.b) * 0.08
            } else {
                value.r *= 0.9
                value.g *= 0.9
                value.b *= 0.9
            }
        }
        return value
    }

    private static func legibleSolid(_ source: (r: Double, g: Double, b: Double)) -> Color {
        let value = legibleRGB(source, background: (1, 1, 1), towardWhite: false)
        return Color(red: value.r, green: value.g, blue: value.b)
    }

    static var accentSolid: Color { cachedAccentSolidColor }
    static var accentWarmSolid: Color { cachedWarmSolidColor }

    /// Accent colors are referenced 160+ times in view bodies. Recomputing the
    /// 24-step contrast loop on every access was pure waste; rebuild only when
    /// the person actually picks a new accent.
    private static func rebuildAccentCache() {
        let value = parseHex(cachedAccentHex) ?? (0.86, 0.39, 0.51)
        cachedAccentColor = Color(red: value.r, green: value.g, blue: value.b)
        let warm = (
            r: min(1, value.r * 0.58 + 0.39),
            g: min(1, value.g * 0.58 + 0.36),
            b: min(1, value.b * 0.58 + 0.36)
        )
        cachedWarmColor = Color(red: warm.r, green: warm.g, blue: warm.b)
        cachedWarmSolidColor = legibleSolid(warm)
        cachedVioletColor = Color(
            red: min(1, value.r * 0.67 + 0.19),
            green: min(1, value.g * 0.70 + 0.16),
            blue: min(1, value.b * 0.67 + 0.25)
        )
        cachedAccentSolidColor = legibleSolid(value)
        let onLight = legibleRGB(value, background: (1, 1, 1), towardWhite: false)
        let onDark = legibleRGB(value, background: (0.108, 0.114, 0.136), towardWhite: true)
        cachedAccentForegroundColor = Color(uiColor: UIColor { traits in
            let pick = traits.userInterfaceStyle == .dark ? onDark : onLight
            return UIColor(red: pick.r, green: pick.g, blue: pick.b, alpha: 1)
        })
    }

    static let fontDefaultsKey = "LumiFontChoice"
    private static var cachedFontChoice: LumiFontChoice = .system
    private static var cachedFontNames: [LumiFontChoice: String] = [:]

    static func setFontChoice(_ choice: LumiFontChoice) {
        guard choice != cachedFontChoice else { return }
        cachedFontChoice = choice
        UserDefaults.standard.set(choice.rawValue, forKey: fontDefaultsKey)
    }

    static var fontChoice: LumiFontChoice {
        cachedFontChoice
    }

    /// All UI text goes through this helper so the Settings > Font picker can
    /// switch between readable Chinese typefaces without rewriting every view.
    static func font(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default, choice: LumiFontChoice? = nil) -> Font {
        let selected = choice ?? fontChoice
        // Respect the system text size while keeping dense controls from
        // growing past a layout they can contain (up to 160%). The extra
        // headroom at AX sizes is handled by multiline text and flexible
        // stack layouts elsewhere.
        let scaledSize = min(size * 1.6, UIFontMetrics.default.scaledValue(for: size))
        if selected == .rounded {
            return .system(size: scaledSize, weight: weight, design: .rounded)
        }
        guard let keyword = selected.familyKeyword else {
            return .system(size: scaledSize, weight: weight, design: design)
        }
        if let name = cachedFontName(for: selected, keyword: keyword) {
            return .custom(name, size: scaledSize).weight(weight)
        }
        // The chosen face is not installed on this iPhone: fall through to the
        // readable system face instead of showing blank glyphs.
        return .system(size: scaledSize, weight: weight, design: design)
    }

    /// Resolving a font by scanning UIFont.familyNames is expensive and the
    /// result never changes during a launch. Cache it so a page body with 50+
    /// text styles does not repeat that work on every clock tick.
    private static func cachedFontName(for choice: LumiFontChoice, keyword: String) -> String? {
        if let existing = cachedFontNames[choice] { return existing.isEmpty ? nil : existing }
        var resolved = ""
        for family in UIFont.familyNames where family.localizedCaseInsensitiveContains(keyword) {
            let names = UIFont.fontNames(forFamilyName: family)
            if let name = names.first(where: { $0.localizedCaseInsensitiveContains("Regular") }) ?? names.first(where: { !$0.localizedCaseInsensitiveContains("Bold") && !$0.localizedCaseInsensitiveContains("Black") }) ?? names.first {
                resolved = name
                break
            }
        }
        cachedFontNames[choice] = resolved
        return resolved.isEmpty ? nil : resolved
    }

    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.058, blue: 0.074, alpha: 1)
            : UIColor(red: 0.965, green: 0.965, blue: 0.976, alpha: 1)
    })

    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.108, green: 0.114, blue: 0.136, alpha: 1)
            : UIColor.white
    })

    static let raised = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.145, green: 0.153, blue: 0.182, alpha: 1)
            : UIColor(red: 0.955, green: 0.955, blue: 0.972, alpha: 1)
    })

    static let stroke = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.10)
            : UIColor(white: 0.12, alpha: 0.09)
    })

    static let strokeStrong = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.18)
            : UIColor(white: 0.12, alpha: 0.16)
    })

    static let ringTrack = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.09)
            : UIColor(white: 0.12, alpha: 0.08)
    })

    static let secondaryLabel = Color(uiColor: .secondaryLabel)
    static let tertiaryLabel = Color(uiColor: .tertiaryLabel)

    static let displayFont = LumiTheme.font(size: 36, weight: .bold, design: .rounded)
    static let sectionFont = LumiTheme.font(size: 20, weight: .bold, design: .rounded)
    static let cardTitleFont = LumiTheme.font(size: 21, weight: .semibold, design: .rounded)

    static func tint(_ color: LumiColor) -> LinearGradient {
        LinearGradient(colors: color.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct LumiBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LumiTheme.background.ignoresSafeArea()
            RadialGradient(
                colors: [LumiTheme.accent.opacity(scheme == .dark ? 0.16 : 0.13), .clear],
                center: .topTrailing, startRadius: 10, endRadius: 420
            )
            .ignoresSafeArea()
            RadialGradient(
                colors: [Color(red: 0.40, green: 0.55, blue: 0.92).opacity(scheme == .dark ? 0.11 : 0.10), .clear],
                center: .topLeading, startRadius: 10, endRadius: 380
            )
            .ignoresSafeArea()
            // Carry a little ambient colour through the home-indicator
            // safe area so it reads as part of the page, not a black shelf.
            RadialGradient(
                colors: [LumiTheme.accentWarm.opacity(scheme == .dark ? 0.10 : 0.08), .clear],
                center: .bottom, startRadius: 24, endRadius: 300
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Cards

struct LumiCardModifier: ViewModifier {
    var corner: CGFloat = 24
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LumiTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(LumiTheme.stroke, lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.07), radius: 18, x: 0, y: 9)
    }
}

extension View {
    func lumiCard(corner: CGFloat = 24, padding: CGFloat = 18) -> some View {
        modifier(LumiCardModifier(corner: corner, padding: padding))
    }

    func lumiTintedCard(_ tint: [Color], corner: CGFloat = 24, padding: CGFloat = 18) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(LumiTheme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: tint.map { $0.opacity(0.16) },
                                    startPoint: .topLeading, endPoint: .bottomTrailing
                                )
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(LumiTheme.stroke, lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.07), radius: 18, x: 0, y: 9)
    }
}

extension Color {
    init?(hex: String) {
        guard let value = LumiTheme.parseHex(hex) else { return nil }
        self.init(red: value.r, green: value.g, blue: value.b)
    }

    func hexString() -> String {
        let uiColor = UIColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return LumiTheme.defaultAccentHex }
        return String(format: "#%02X%02X%02X", Int(round(red * 255)), Int(round(green * 255)), Int(round(blue * 255)))
    }
}

/// SwiftUI's `.preferredColorScheme(nil)` sometimes leaves an already-presented
/// sheet on its previous dark UIKit trait. This zero-size bridge clears or sets
/// the presented controller's override directly so “跟随系统” really follows
/// the system while the Settings sheet stays open.
struct LumiInterfaceStyleBridge: UIViewControllerRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.style = style
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.setStyle(style)
    }

    final class Controller: UIViewController {
        var style: UIUserInterfaceStyle = .unspecified

        func setStyle(_ newStyle: UIUserInterfaceStyle) {
            guard style != newStyle else { return }
            style = newStyle
            applyStyleIfNeeded()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            applyStyleIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyStyleIfNeeded()
        }

        func applyStyleIfNeeded() {
            guard isViewLoaded else { return }
            var top: UIViewController? = self
            while let parent = top?.parent { top = parent }
            guard let top, top.overrideUserInterfaceStyle != style else { return }
            // Assigning the override invalidates the trait collection on its
            // own. Forcing layoutIfNeeded here used to synchronously lay out the
            // whole Settings sheet on every SwiftUI update pass.
            top.overrideUserInterfaceStyle = style
        }
    }
}

// MARK: - Button styles

struct LumiPressStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(LumiMotion.press, value: configuration.isPressed)
    }
}

struct LumiPrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    var destructive: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let colors: [Color] = destructive
            ? [Color(red: 0.82, green: 0.29, blue: 0.34), Color(red: 0.72, green: 0.21, blue: 0.27)]
            : [LumiTheme.accentSolid, LumiTheme.accentWarmSolid]
        let shadowColor: Color = destructive ? Color(red: 0.72, green: 0.21, blue: 0.27) : LumiTheme.accentSolid
        configuration.label
            .font(LumiTheme.font(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colors,
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8))
            .shadow(color: shadowColor.opacity(configuration.isPressed ? 0.12 : 0.25), radius: configuration.isPressed ? 5 : 13, y: configuration.isPressed ? 2 : 6)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(LumiMotion.press, value: configuration.isPressed)
    }
}

struct LumiSecondaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LumiTheme.font(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                Capsule(style: .continuous)
                    .fill(LumiTheme.card)
            )
            .overlay(Capsule().strokeBorder(LumiTheme.strokeStrong, lineWidth: 0.8))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(LumiMotion.press, value: configuration.isPressed)
    }
}

struct LumiToolbarAction: View {
    enum Kind { case primary, neutral, destructive }
    let title: String
    var symbol: String? = nil
    var kind: Kind = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(LumiTheme.font(size: 12, weight: .bold))
                }
                Text(L10n(title))
            }
            .font(LumiTheme.font(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Capsule().fill(background))
            .overlay(Capsule().strokeBorder(border, lineWidth: 0.8))
            .shadow(color: shadow, radius: kind == .primary ? 5 : 0, y: kind == .primary ? 2 : 0)
        }
        .buttonStyle(LumiPressStyle(scale: 0.95))
        .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .neutral: return LumiTheme.secondaryLabel
        case .destructive: return Color.red
        }
    }
    private var background: Color {
        switch kind {
        case .primary: return LumiTheme.accentSolid
        case .neutral: return LumiTheme.raised.opacity(0.86)
        case .destructive: return Color.red.opacity(0.11)
        }
    }
    private var border: Color {
        switch kind {
        case .primary: return Color.white.opacity(0.2)
        case .neutral: return LumiTheme.stroke
        case .destructive: return Color.red.opacity(0.22)
        }
    }
    private var shadow: Color {
        kind == .primary ? LumiTheme.accentSolid.opacity(0.24) : .clear
    }
}

struct LumiIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 40
    var tint: Color? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint ?? Color.primary)
                .frame(width: size, height: size)
                .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

// MARK: - Feedback

enum LumiFeedback {
    // Reuse the generators and pre-warm the Taptic Engine. Creating a fresh
    // generator for every tap made the vibration arrive a beat later than the
    // visual press; priming after launch/foreground and before each impact
    // keeps touch feedback rhythmically locked to the UI.
    private static let impactGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func prepare() {
        impactGenerator.prepare()
        selectionGenerator.prepare()
        notificationGenerator.prepare()
    }

    static func tap() {
        impactGenerator.prepare()
        impactGenerator.impactOccurred(intensity: 0.82)
    }
    static func selection() {
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }
    static func success(enabled: Bool) {
        guard enabled else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.success)
    }
    static func warning(enabled: Bool) {
        guard enabled else { return }
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(.warning)
    }
    static func chime(_ style: LumiChimeStyle = .soft) {
        AudioServicesPlaySystemSound(style.systemSoundID)
    }
}

// MARK: - Shared components

/// A tiny async image loader for diary photos. Reading PhotoKit (especially
/// iCloud originals) or decoding a file synchronously inside a SwiftUI body
/// blocks scrolling; this view gives the placeholder the final frame size and
/// fills it in when the image arrives.
struct LumiStoredImage<Content: View>: View {
    let assetID: String?
    let fileName: String?
    let targetSize: CGSize
    @ViewBuilder let content: (UIImage) -> Content
    @State private var image: UIImage?
    @State private var loadingKey = ""

    init(
        assetID: String? = nil,
        fileName: String? = nil,
        targetSize: CGSize,
        @ViewBuilder content: @escaping (UIImage) -> Content
    ) {
        self.assetID = assetID
        self.fileName = fileName
        self.targetSize = targetSize
        self.content = content
    }

    var body: some View {
        ZStack {
            LumiTheme.raised
            if let image {
                content(image)
            }
        }
        .task(id: "\(assetID ?? "")|\(fileName ?? "")") {
            let key = "\(assetID ?? "")|\(fileName ?? "")"
            loadingKey = key
            let loaded: UIImage?
            if let assetID {
                loaded = await LumiPhotoLibrary.requestImage(for: assetID, targetSize: targetSize)
            } else if let fileName {
                loaded = await Task.detached(priority: .utility) {
                    LumiPhotoStore.image(named: fileName)
                }.value
            } else {
                loaded = nil
            }
            // PhotoKit requests may ignore cancellation and complete after a
            // recycled row now shows another photo. Only the latest key may
            // publish its image.
            guard !Task.isCancelled, loadingKey == key else { return }
            image = loaded
        }
    }
}

struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lumiTabActive) private var tabActive
    var color: Color = LumiTheme.accent
    @State private var pulsing = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .background(Circle().fill(color.opacity(0.16)).frame(width: 14, height: 14))
            .scaleEffect(tabActive && pulsing ? 1.5 : 0.9)
            .opacity(tabActive && pulsing ? 0.45 : 1)
            .animation(reduceMotion || !tabActive ? nil : Animation.easeInOut(duration: 1.7).repeatForever(autoreverses: true), value: pulsing)
            .onAppear { pulsing = tabActive && !reduceMotion }
            .onChange(of: tabActive) { _, active in
                pulsing = active && !reduceMotion
            }
            .accessibilityHidden(true)
    }
}

struct BrandTile: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.87, green: 0.43, blue: 0.54), Color(red: 0.91, green: 0.60, blue: 0.50), Color(red: 0.95, green: 0.77, blue: 0.57)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "heart.fill")
                .font(LumiTheme.font(size: size * 0.43, weight: .semibold))
                .foregroundStyle(.white.opacity(0.96))
                .overlay(alignment: .trailing) {
                    Capsule().fill(.white).frame(width: 2, height: size * 0.19).offset(x: 1, y: -size * 0.01)
                }
        }
        .frame(width: size, height: size)
        .shadow(color: LumiTheme.accent.opacity(0.24), radius: 8, y: 4)
        .accessibilityHidden(true)
    }
}

struct ProgressRing: View {
    var progress: Double
    var colors: [Color]
    var lineWidth: CGFloat = 13
    var glow: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let clamped = min(1, max(0, progress))
        ZStack {
            Circle().stroke(LumiTheme.ringTrack, lineWidth: lineWidth)
            if clamped > 0.001 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(gradient: Gradient(colors: colors + [colors[0]]), center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(glow ? 0.42 : 0), radius: glow ? 11 : 0)
                if glow {
                    Circle()
                        .trim(from: 0, to: clamped)
                        .stroke(
                            AngularGradient(gradient: Gradient(colors: colors + [colors[0]]), center: .center),
                            style: StrokeStyle(lineWidth: lineWidth + 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .blur(radius: 10)
                        .opacity(0.28)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: clamped)
        .accessibilityHidden(true)
    }
}

struct SectionTitle: View {
    let kicker: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n(kicker).uppercased())
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .tracking(1.7)
                .foregroundStyle(LumiTheme.accentForeground)
            Text(L10n(title))
                .font(LumiTheme.displayFont)
                .tracking(-1.2)
                .foregroundStyle(.primary)
            Text(L10n(subtitle))
                .font(LumiTheme.font(size: 14, weight: .regular))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyStateView<Action: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(LinearGradient(colors: [LumiTheme.accent.opacity(0.25), LumiTheme.accentWarm.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84, height: 84)
                Image(systemName: symbol)
                    .font(LumiTheme.font(size: 32, weight: .medium))
                    .foregroundStyle(LumiTheme.accentForeground)
            }
            Text(L10n(title))
                .font(LumiTheme.font(size: 21, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text(L10n(message))
                .font(LumiTheme.font(size: 14))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            action()
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
        .padding(.horizontal, 22)
        .lumiCard(corner: 28, padding: 0)
    }
}

struct LumiScrollClockModifier: ViewModifier {
    @EnvironmentObject private var store: LumiStore

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                switch phase {
                case .idle:
                    store.setScrolling(false)
                default:
                    store.setScrolling(true)
                }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Pauses the 0.5 s app-wide clock refresh while the user is scrolling, so
    /// ProMotion scrolling does not get interrupted by whole-page re-evaluation.
    func lumiScrollClock() -> some View {
        modifier(LumiScrollClockModifier())
    }
}
