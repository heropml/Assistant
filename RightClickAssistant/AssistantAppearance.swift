import SwiftUI

@MainActor
final class SkinStore: ObservableObject {
    static let shared = SkinStore()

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
        NSApp.applicationIconImage = selection == .aurora ? NSImage(named: "AuroraIcon") : nil
    }
}

struct AssistantIcon: View {
    @Environment(\.assistantSkin) private var skin
    let size: CGFloat

    var body: some View {
        let name = skin == .moonlight ? "AppIcon" : "AuroraIcon"
        Image(nsImage: Bundle.main.image(forResource: NSImage.Name(name)) ?? NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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
            if !reduceTransparency && skin == .moonlight {
                MoonlightBackdrop(dark: dark)
                    .blur(radius: subdued ? 16 : 0)
                    .opacity(subdued ? 0.36 : 1)
            } else if !reduceTransparency {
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
                .blur(radius: subdued ? 24 : 0)
                .opacity(subdued ? 0.34 : 1)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: skin)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

    @ViewBuilder
    func assistantButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }

    func assistantPanel(radius: CGFloat = 20) -> some View {
        modifier(AssistantPanel(radius: radius))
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
        let fill = dark ? (moonlight ? Color(white: 0.16) : Color(red: 0.09, green: 0.11, blue: 0.16)) : Color.white
        let opacity = moonlight ? 0.82 : (dark ? 0.43 : 0.52)
        content
            .background {
                shape.fill(reduceTransparency ? Color(nsColor: .controlBackgroundColor) : fill.opacity(opacity))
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
