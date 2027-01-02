import SwiftUI

enum AssistantColorMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let preferenceKey = "assistantColorMode"
    var id: String { rawValue }

    static func read(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: String {
        switch self {
        case .system: L10n.tr("跟随系统")
        case .light: L10n.tr("始终浅色")
        case .dark: L10n.tr("始终深色")
        }
    }

    var menuTitle: String {
        switch self {
        case .system: L10n.tr("系统")
        case .light: L10n.tr("浅色")
        case .dark: L10n.tr("深色")
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class SkinStore: ObservableObject {
    static let shared = SkinStore()

    @Published var colorMode = AssistantColorMode.read() {
        didSet {
            guard colorMode != oldValue else { return }
            // Only the host overrides its appearance. nil restores live system changes.
            UserDefaults.standard.set(colorMode.rawValue, forKey: AssistantColorMode.preferenceKey)
            NSApp.appearance = colorMode.appearance
        }
    }

    @Published var selection: AssistantSkin {
        didSet {
            guard selection != oldValue else { return }
            let defaults = SharedPreferences.defaults
            defaults.set(selection.rawValue, forKey: AssistantSkin.preferenceKey)
            defaults.synchronize()
            updateDockIcon()
        }
    }

    private init() {
        let defaults = SharedPreferences.defaults
        let key = AssistantSkin.preferenceKey
        // The original skin preview saved explicit choices in the app's own domain.
        if defaults.object(forKey: key) == nil, let previous = UserDefaults.standard.string(forKey: key),
           let skin = AssistantSkin(rawValue: previous) {
            defaults.set(skin.rawValue, forKey: key)
            defaults.synchronize()
        }
        selection = AssistantSkin.read(from: defaults)
    }

    func updateDockIcon() {
        NSApp.applicationIconImage = selection == .moonlight ? nil : NSImage(named: NSImage.Name(selection.iconName))
    }
}

struct AppearanceMenuItems: View {
    @ObservedObject var appearance: SkinStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Picker(L10n.tr("外观"), selection: $appearance.selection) {
            ForEach(AssistantSkin.allCases) { choice in
                Label {
                    Text(choice.title)
                } icon: {
                    Image(nsImage: AppearanceThumbnail.skin(choice, scheme).image)
                        .renderingMode(.original)
                }
                .tag(choice)
            }
        }
        .pickerStyle(.inline)
        Divider()
        Picker(L10n.tr("明暗模式"), selection: $appearance.colorMode) {
            ForEach(AssistantColorMode.allCases) { mode in
                Label {
                    Text(mode.menuTitle)
                } icon: {
                    Image(nsImage: AppearanceThumbnail.mode(mode).image)
                        .renderingMode(.original)
                }
                .accessibilityLabel(mode.title)
                .tag(mode)
            }
        }
        .pickerStyle(.inline)
    }
}

extension Bundle {
    // Compiling a catalog alongside AppIcon can quantize its colors differently.
    // Load the exact menu resources Finder uses, falling back for standalone previews.
    static let finderArtwork: Bundle = {
        guard let url = Bundle.main.builtInPlugInsURL?.appendingPathComponent("RightClickFinderExtension.appex"),
              let bundle = Bundle(url: url), bundle.url(forResource: "Assets", withExtension: "car") != nil else {
            return .main
        }
        return bundle
    }()
}

struct AssistantIcon: View {
    @Environment(\.assistantSkin) private var skin
    let size: CGFloat

    var body: some View {
        Image(nsImage: Bundle.main.image(forResource: NSImage.Name(skin.iconName)) ?? NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(nsColor: NSColor(rgb: rgb))
    }
}

// Native menu items use the image's intrinsic size to position the title.
@MainActor
enum AppearanceThumbnail: Hashable {
    case skin(AssistantSkin, ColorScheme)
    case mode(AssistantColorMode)

    private static var cache: [Self: NSImage] = [:]

    var image: NSImage {
        if let cached = Self.cache[self] { return cached }
        let frame = RoundedRectangle(cornerRadius: 4, style: .continuous)
        let dark = switch self {
        case .skin(_, .dark), .mode(.dark): true
        default: false
        }
        let renderer = ImageRenderer(content:
            artwork
                .frame(width: 28, height: 16)
                .clipShape(frame)
                .overlay(frame.strokeBorder((dark ? Color.white : .black).opacity(0.2), lineWidth: 0.5))
        )
        renderer.scale = 2
        guard let image = renderer.nsImage else { return NSImage() }
        Self.cache[self] = image
        return image
    }

    @ViewBuilder private var artwork: some View {
        switch self {
        case let .skin(skin, scheme):
            skin.backdrop(dark: scheme == .dark, thumbnail: true)
        case let .mode(mode):
            let colors: (background: UInt32, symbol: UInt32) = switch mode {
            case .system: (0xDFEAFB, 0x285DB5)
            case .light: (0xFFF4D9, 0xC56700)
            case .dark: (0x263455, 0xE0E8FF)
            }
            Color(rgb: colors.background).overlay {
                Image(systemName: mode.symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: colors.symbol))
            }
        }
    }
}

extension AssistantSkin {
    @ViewBuilder
    fileprivate func backdrop(dark: Bool, thumbnail: Bool = false) -> some View {
        switch self {
        case .moonlight: MoonlightBackdrop(dark: dark)
        case .aurora: AuroraBackdrop(dark: dark)
        case .pine: LandscapeBackdrop(scene: .pine, dark: dark, thumbnail: thumbnail)
        case .sunset: LandscapeBackdrop(scene: .sunset, dark: dark, thumbnail: thumbnail)
        }
    }

    /// Adapt labels and outlines to light and dark materials.
    var accent: Color {
        switch self {
        case .moonlight: .accentColor
        case .aurora: .indigo
        case .pine, .sunset: Color(nsColor: symbolPalette.first ?? .controlAccentColor)
        }
    }

    /// Controls with white content need a deeper shade even in dark mode.
    var buttonTint: Color {
        switch self {
        case .moonlight: .accentColor
        case .aurora: Color(rgb: 0x2859DD)
        case .pine: Color(rgb: 0x087463)
        case .sunset: Color(rgb: 0xBB3D47)
        }
    }

    func heading(size: CGFloat) -> Font {
        switch self {
        case .moonlight: .system(size: size, weight: .semibold)
        case .aurora: .system(size: size, weight: .bold, design: .rounded)
        case .pine: .system(size: size, weight: .semibold, design: .rounded)
        case .sunset: .system(size: size, weight: .bold, design: .serif)
        }
    }

    func panelFill(dark: Bool) -> Color {
        switch self {
        case .moonlight: (dark ? Color(white: 0.16) : .white).opacity(0.82)
        case .aurora: (dark ? Color(rgb: 0x171C29) : .white).opacity(dark ? 0.43 : 0.52)
        case .pine: Color(rgb: dark ? 0x122E2B : 0xFAFFFC).opacity(0.77)
        case .sunset: Color(rgb: dark ? 0x351D2A : 0xFFF9F3).opacity(0.78)
        }
    }
}

extension EnvironmentValues {
    @Entry var assistantSkin: AssistantSkin = .standard
}

/// A single backdrop gives the navigation and controls color to pick up.
/// The curves are drawn at the window's actual size, including in full screen.
struct AssistantBackdrop: View {
    @Environment(\.assistantSkin) private var skin
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var subdued = false

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency {
                skin.backdrop(dark: dark)
                    .blur(radius: subdued ? 16 : 0)
                    .opacity(subdued ? 0.36 : 1)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: skin)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AuroraBackdrop: View {
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            let bounds = Path(CGRect(origin: .zero, size: size))
            let sky = dark
                ? [Color(red: 0.06, green: 0.28, blue: 0.43), Color(red: 0.08, green: 0.12, blue: 0.22),
                   Color(red: 0.16, green: 0.12, blue: 0.29)]
                : [Color(red: 0.57, green: 0.86, blue: 1), Color(red: 0.88, green: 0.94, blue: 1),
                   Color(red: 0.86, green: 0.83, blue: 1)]
            context.fill(bounds, with: .linearGradient(
                Gradient(colors: sky), startPoint: p(0, 0), endPoint: p(0.9, 0.85)
            ))

            func fold(_ start: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ end: CGPoint,
                      colors: [Color], from: CGPoint, to: CGPoint) {
                var edge = Path()
                edge.move(to: start)
                edge.addCurve(to: end, control1: c1, control2: c2)
                var sheet = edge
                sheet.addLine(to: p(1, 1))
                sheet.addLine(to: p(0, 1))
                sheet.closeSubpath()
                context.fill(sheet, with: .linearGradient(Gradient(colors: colors), startPoint: from, endPoint: to))
                context.stroke(edge, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.52), .white.opacity(0.05), .white.opacity(0.18)]),
                    startPoint: start, endPoint: end
                ), lineWidth: 1)
            }
            let light = Color.white.opacity(dark ? 0.10 : 0.55)
            let lagoon = Color(red: 0.02, green: 0.77, blue: 0.94)
            let blue = Color(red: 0.05, green: 0.35, blue: 0.96)
            let violet = Color(red: 0.47, green: 0.32, blue: 0.96)
            fold(p(0, 0.47), p(0.32, 0.65), p(0.55, 0.05), p(1, -0.1),
                 colors: [light, .clear, violet.opacity(0.32)], from: p(0.45, 0.14), to: p(0.68, 0.7))
            fold(p(0, 0.25), p(0.17, 0.91), p(0.47, 1.06), p(1, 0.32),
                 colors: [lagoon.opacity(0.72), blue.opacity(0.48), .clear], from: p(0.04, 0.46), to: p(0.35, 0.34))
            fold(p(0, 0.83), p(0.3, 0.79), p(0.52, 0.23), p(1, 0.19),
                 colors: [light, .clear, violet.opacity(0.42)], from: p(0.52, 0.24), to: p(0.78, 0.97))
            fold(p(0, 0.60), p(0.27, 1.24), p(0.72, 1.05), p(1, 0.51),
                 colors: [blue.opacity(0.68), violet.opacity(0.55), light], from: p(0.05, 0.83), to: p(1, 0.89))
        }
    }
}

/// The bright rim sits under the sidebar and toolbar, leaving the list neutral.
private struct MoonlightBackdrop: View {
    let dark: Bool

    var body: some View {
        let silver = dark ? Color(red: 0.10, green: 0.11, blue: 0.14) : Color(red: 0.96, green: 0.97, blue: 0.99)
        let ice = dark ? Color(red: 0.22, green: 0.34, blue: 0.49) : Color(red: 0.68, green: 0.81, blue: 0.96)
        let rim = dark ? Color(red: 0.61, green: 0.81, blue: 1) : Color.white
        let edge = dark ? Color(red: 0.04, green: 0.08, blue: 0.14) : Color(red: 0.50, green: 0.63, blue: 0.81)
        Canvas { context, size in
            let w = size.width, h = size.height
            let bounds = Path(CGRect(origin: .zero, size: size))
            context.fill(bounds, with: .color(silver))
            func lens(center: CGPoint, radius: CGFloat) {
                context.fill(bounds, with: .radialGradient(Gradient(stops: [
                    .init(color: ice.opacity(0.90), location: 0),
                    .init(color: ice.opacity(0.42), location: 0.38),
                    .init(color: rim.opacity(0.46), location: 0.50),
                    .init(color: edge.opacity(0.36), location: 0.504),
                    .init(color: ice.opacity(0.55), location: 0.56),
                    .init(color: rim.opacity(0.26), location: 0.68),
                    .init(color: rim.opacity(0.85), location: 0.71),
                    .init(color: edge.opacity(0.35), location: 0.714),
                    .init(color: ice.opacity(0.30), location: 0.76),
                    .init(color: ice.opacity(0), location: 1)
                ]), center: center, startRadius: 0, endRadius: radius))
            }
            let scale = min(w, h * 1.45)
            lens(center: CGPoint(x: -0.14 * scale, y: h * 1.08), radius: scale * 0.82)
            lens(center: CGPoint(x: w * 1.04, y: -0.426 * scale + min(52, h * 0.08)), radius: scale * 0.60)
        }
    }
}

extension View {
    func assistantTheme(_ skin: AssistantSkin) -> some View {
        environment(\.assistantSkin, skin)
            .tint(skin.accent)
    }

    @ViewBuilder
    func assistantGlassGroup(spacing: CGFloat = 6) -> some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }

    /// Reserve glass for navigation, menus and controls. macOS 14/15 keep the same layout.
    @ViewBuilder
    func assistantGlass<S: Shape>(in shape: S, interactive: Bool = false, tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(tint ?? .clear, in: shape)
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.32), lineWidth: 1).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.08), radius: 9, y: 3)
        }
    }

    func assistantButton(prominent: Bool = false) -> some View {
        modifier(AssistantButton(prominent: prominent))
    }

    func assistantPanel(radius: CGFloat = 20) -> some View {
        modifier(AssistantPanel(radius: radius))
    }
}

private struct AssistantButton: ViewModifier {
    @Environment(\.assistantSkin) private var skin
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            if prominent {
                content.buttonStyle(.glassProminent).tint(skin.buttonTint)
            } else {
                content.buttonStyle(.glass).tint(nil as Color?)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent).tint(skin.buttonTint)
        } else {
            content.buttonStyle(.bordered).tint(nil as Color?)
        }
    }
}

private struct AssistantPanel: ViewModifier {
    @Environment(\.assistantSkin) private var skin
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        let moonlight = skin == .moonlight
        content
            .background {
                shape.fill(reduceTransparency ? Color(nsColor: .controlBackgroundColor) : skin.panelFill(dark: dark))
                    .background(.ultraThinMaterial, in: shape)
                    .shadow(color: .black.opacity(dark ? 0.13 : 0.06), radius: moonlight ? 6 : 14, y: moonlight ? 2 : 5)
            }
            .overlay {
                let border = moonlight ? Color.primary.opacity(0.10) : .white.opacity(dark ? 0.15 : 0.7)
                shape.strokeBorder(contrast == .increased ? Color.primary.opacity(0.6) : border)
                    .allowsHitTesting(false)
            }
    }
}
