import AppKit

enum AssistantSkin: String, CaseIterable, Identifiable, Sendable {
    case moonlight
    case aurora
    case pine
    case sunset

    static let preferenceKey = "assistantSkin"
    static let standard = AssistantSkin.moonlight

    static func read(from defaults: UserDefaults = SharedPreferences.defaults) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? standard
    }

    var id: String { rawValue }
    var iconName: String {
        switch self {
        case .moonlight: "AppIcon"
        case .aurora: "AuroraIcon"
        case .pine: "PineIcon"
        case .sunset: "SunsetIcon"
        }
    }

    var menuMark: String {
        switch self {
        case .moonlight: "AssistantMark"
        case .aurora: "AuroraMark"
        case .pine: "PineMark"
        case .sunset: "SunsetMark"
        }
    }

    var title: String {
        switch self {
        case .moonlight: L10n.tr("月白")
        case .aurora: L10n.tr("极光")
        case .pine: L10n.tr("松岚")
        case .sunset: L10n.tr("落霞")
        }
    }

    // Aurora tiles always have a dark base. Finder symbols also need a light-menu variant.
    static let neon = (cyan: UInt32(0x00E5FF), pink: UInt32(0xFF2BD6), violet: UInt32(0x7B3CFF))

    // Resolve against the menu's actual appearance, which can differ from the app's.
    var symbolPalette: [NSColor] {
        switch self {
        case .moonlight: []
        case .aurora: [
            .adaptive(0x007B9A, Self.neon.cyan),
            .adaptive(0xC216A3, Self.neon.pink),
            .adaptive(Self.neon.violet, 0xB79AFF)
        ]
        case .pine: [.adaptive(0x067362, 0x6FE4C3), .adaptive(0x328478, 0xBAEACA)]
        case .sunset: [.adaptive(0xB33749, 0xFF967D), .adaptive(0xC45920, 0xFFD28F)]
        }
    }
}

extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    fileprivate static func adaptive(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            NSColor(rgb: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        }
    }
}

enum ActionIconSource: Equatable {
    case illustration(String)
    case application(URL)
    case symbol(String)
}

extension ConfiguredAction {
    var fallbackSymbolName: String { kind == .terminal ? "terminal" : kind.symbolName }

    // The list, preview and Finder must agree on when to keep a user's own icon.
    func iconSource(for skin: AssistantSkin) -> ActionIconSource {
        let name = symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let asset = auroraIconName {
            if skin == .aurora { return .illustration(asset) }
            if kind == .terminal { return .symbol("terminal") }
        }
        if kind == .application || kind == .terminal,
           name.isEmpty || name == kind.symbolName, let url = installedApplicationURL() {
            return .application(url)
        }
        return .symbol(name.isEmpty ? fallbackSymbolName : name)
    }

    // Only use the original illustrations while the user keeps the built-in symbol.
    var auroraIconName: String? {
        switch (id, symbolName.trimmingCharacters(in: .whitespacesAndNewlines)) {
        case ("builtin.copyPath", "point.topleft.down.to.point.bottomright.curvepath"):
            "ActionCopyPath"
        case ("template.text", "doc.badge.plus"):
            "ActionNewTextFile"
        case ("terminal.system", "apple.terminal") where bundleIdentifier == "com.apple.Terminal":
            "ActionTerminal"
        default:
            nil
        }
    }
}

/// Finder and the in-app preview share the same renderer. Each cache belongs to one skin.
final class MenuArtwork {
    let skin: AssistantSkin
    private let bundle: Bundle
    private var imageCache: [String: NSImage] = [:]
    private static let imageCacheLimit = 256

    init(skin: AssistantSkin, bundle: Bundle = .main) {
        self.skin = skin
        self.bundle = bundle
    }

    func menuImage(for action: ConfiguredAction, description: String) -> NSImage? {
        switch action.iconSource(for: skin) {
        case .illustration(let name):
            return bundledActionImage(named: name, description: description)
                ?? symbolImage(named: action.symbolName, fallbackName: action.fallbackSymbolName, description: description)
        case .symbol(let name):
            return symbolImage(named: name, fallbackName: action.fallbackSymbolName, description: description)
        case .application(let applicationURL):
            return cachedImage("app|\(applicationURL.path)|\(description)") {
                let source = NSWorkspace.shared.icon(forFile: applicationURL.path)
                let image = (source.copy() as? NSImage) ?? source
                image.size = NSSize(width: 16, height: 16)
                image.accessibilityDescription = description
                return image
            }
        }
    }

    private func cachedImage(_ key: String, make: () -> NSImage?) -> NSImage? {
        if let cached = imageCache[key] { return cached }
        guard let image = make() else { return nil }
        if imageCache.count >= Self.imageCacheLimit {
            imageCache.removeAll(keepingCapacity: true)
        }
        imageCache[key] = image
        return image
    }

    func symbolImage(
        named name: String,
        fallbackName: String,
        description: String
    ) -> NSImage? {
        cachedImage("symbol|\(name)|\(fallbackName)|\(description)") {
            renderSymbolImage(named: name, fallbackName: fallbackName, description: description)
        }
    }

    private func renderSymbolImage(
        named name: String,
        fallbackName: String,
        description: String
    ) -> NSImage? {
        guard let source = NSImage(systemSymbolName: name, accessibilityDescription: description)
                ?? NSImage(systemSymbolName: fallbackName, accessibilityDescription: description) else {
            return nil
        }
        var style = NSImage.SymbolConfiguration(pointSize: 13, weight: skin == .moonlight ? .medium : .semibold)
        let palette = skin.symbolPalette
        if !palette.isEmpty {
            style = style.applying(NSImage.SymbolConfiguration(paletteColors: palette))
        }
        let configured = source.withSymbolConfiguration(style) ?? source
        let image = (configured.copy() as? NSImage) ?? configured
        image.size = NSSize(width: 16, height: 16)
        image.isTemplate = skin == .moonlight
        image.accessibilityDescription = description
        return image
    }

    private func bundledActionImage(named name: String, description: String) -> NSImage? {
        guard !name.isEmpty else { return nil }
        return cachedImage("asset|\(name)|\(description)") {
            guard let source = bundle.image(forResource: NSImage.Name(name)) else {
                return nil
            }
            let image = (source.copy() as? NSImage) ?? source
            image.size = NSSize(width: 16, height: 16)
            // Action artwork is intentionally multicolour. Marking it as a template makes
            // AppKit discard the cyan/magenta cyber palette and render a monochrome mask.
            image.isTemplate = false
            image.accessibilityDescription = description
            return image
        }
    }

    func brandImage(pointSize: CGFloat, language: AppLanguage) -> NSImage {
        let description = L10n.text("右键助手", language: language)
        let cached = cachedImage("brand|\(pointSize)|\(description)") {
            let assetName = NSImage.Name(skin.menuMark)
            let source = bundle.image(forResource: assetName)
                ?? NSImage(named: assetName)
                ?? NSImage(
                    systemSymbolName: "cursorarrow.click.2",
                    accessibilityDescription: description
                )
                ?? NSImage()
            let image = (source.copy() as? NSImage) ?? source
            image.size = NSSize(width: pointSize, height: pointSize)
            image.isTemplate = skin == .moonlight
            image.accessibilityDescription = description
            return image
        }
        return cached ?? NSImage()
    }
}
