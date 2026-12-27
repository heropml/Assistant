import AppKit

enum AssistantSkin: String, CaseIterable, Identifiable, Sendable {
    case moonlight
    case aurora

    static let preferenceKey = "assistantSkin"
    static let standard = AssistantSkin.moonlight

    static func read(from defaults: UserDefaults = SharedPreferences.defaults) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? standard
    }

    var id: String { rawValue }
    var menuMark: String { self == .moonlight ? "AssistantMark" : "AuroraMark" }
    var title: String {
        switch self {
        case .moonlight: L10n.tr("月白")
        case .aurora: L10n.tr("极光")
        }
    }
}

extension ConfiguredAction {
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
        let configuredName = action.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let asset = action.auroraIconName {
            if skin == .aurora, let image = bundledActionImage(named: asset, description: description) {
                return image
            }
            return symbolImage(named: configuredName, fallbackName: action.kind == .terminal ? "terminal" : action.kind.symbolName,
                               description: description)
        }

        let usesDefaultSymbol = configuredName.isEmpty || configuredName == action.kind.symbolName
        if usesDefaultSymbol,
           (action.kind == .application || action.kind == .terminal),
           let applicationURL = action.installedApplicationURL() {
            return cachedImage("app|\(applicationURL.path)|\(description)") {
                let source = NSWorkspace.shared.icon(forFile: applicationURL.path)
                let image = (source.copy() as? NSImage) ?? source
                image.size = NSSize(width: 16, height: 16)
                image.accessibilityDescription = description
                return image
            }
        }

        let symbolName = configuredName.isEmpty ? action.kind.symbolName : configuredName
        return symbolImage(
            named: symbolName,
            fallbackName: action.kind.symbolName,
            description: description
        )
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
        if skin == .aurora {
            style = style.applying(NSImage.SymbolConfiguration(paletteColors: [
                NSColor(srgbRed: 0, green: 0.898, blue: 1, alpha: 1),
                NSColor(srgbRed: 1, green: 0.169, blue: 0.839, alpha: 1),
                NSColor(srgbRed: 0.482, green: 0.235, blue: 1, alpha: 1),
            ]))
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
