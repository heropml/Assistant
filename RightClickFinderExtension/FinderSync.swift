import Cocoa
import Darwin
import FinderSync
import OSLog

private let finderLog = Logger(
    subsystem: "com.local.RightClickAssistant.FinderExtension",
    category: "menu"
)

private struct MenuActionContext {
    let action: ConfiguredAction
    let urls: [URL]
    let isContainer: Bool

    init(action: ConfiguredAction, urls: [URL], isContainer: Bool) {
        self.action = action
        self.urls = urls
        self.isContainer = isContainer
    }
}

final class FinderSync: FIFinderSync {
    private let controller = FIFinderSyncController.default()
    private let configurationCache = SharedConfigurationCache()
    private var menuActionContexts: [Int: MenuActionContext] = [:]
    private var nextMenuActionTag = 1
    private var artwork = MenuArtwork(skin: .standard, bundle: Bundle(for: FinderSync.self))

    private func refreshArtwork() {
        let skin = AssistantSkin.read()
        if skin != artwork.skin {
            artwork = MenuArtwork(skin: skin, bundle: Bundle(for: FinderSync.self))
        }
    }

    override init() {
        super.init()
        // App Sandbox redirects Foundation's "current home" to the extension
        // container. Finder reports the real POSIX home, so register that path
        // explicitly or Desktop/Documents contextual-menu callbacks never fire.
        var monitoredURLs = Set([
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true),
            URL(fileURLWithPath: "/private/tmp", isDirectory: true),
            URL(fileURLWithPath: "/Users/Shared", isDirectory: true),
        ])
        if let realHomeDirectoryURL = Self.realHomeDirectoryURL() {
            monitoredURLs.insert(realHomeDirectoryURL)
            for relativePath in [
                "Desktop",
                "Documents",
                "Downloads",
                "Movies",
                "Music",
                "Pictures",
                "Public",
                "Library/Mobile Documents/com~apple~CloudDocs",
            ] {
                monitoredURLs.insert(
                    realHomeDirectoryURL
                        .appendingPathComponent(relativePath, isDirectory: true)
                        .standardizedFileURL
                )
            }
        } else {
            finderLog.error("Unable to determine the real POSIX home directory")
        }
        controller.directoryURLs = monitoredURLs
        finderLog.info("Monitoring \(monitoredURLs.count, privacy: .public) directories")
    }

    private static func realHomeDirectoryURL() -> URL? {
        guard let passwordEntry = getpwuid(getuid()),
              let homePath = passwordEntry.pointee.pw_dir else {
            return nil
        }
        let path = String(cString: homePath)
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    override var toolbarItemName: String { L10n.tr("右键助手") }
    override var toolbarItemToolTip: String { L10n.tr("常用 Finder 操作") }
    override var toolbarItemImage: NSImage {
        SharedPreferences.defaults.synchronize()
        refreshArtwork()
        return artwork.brandImage(pointSize: 20, language: .current)
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems
                || menuKind == .contextualMenuForContainer
                || menuKind == .contextualMenuForSidebar
                || menuKind == .toolbarItemMenu else {
            return nil
        }

        // Finder recreates menu items across its extension boundary. Keep the
        // action payload in this principal object and send only the integer tag.
        menuActionContexts.removeAll(keepingCapacity: true)

        let context = targetContext(for: menuKind)
        let urls = context.urls
        let isContainer = context.isContainer
        // The cache synchronizes the shared defaults before comparing data.
        let configuration = configurationCache.configuration()
        refreshArtwork()
        // Read the language once; every title below would otherwise look it up again.
        let language = AppLanguage.current
        let brandTitle = L10n.text("右键助手", language: language)
        let matchContext = ActionMatchContext(urls: urls, isContainer: isContainer)
        let menu = ActionMenu(configuration: configuration, context: matchContext)
        finderLog.info(
            "Building menu kind=\(menuKind.rawValue, privacy: .public) targets=\(urls.count, privacy: .public) applicable=\(menu.visibleCount, privacy: .public)"
        )
        guard menu.visibleCount > 0 else { return nil }

        let root = NSMenu(title: brandTitle)

        for action in menu.favorites {
            root.addItem(menuItem(for: action, urls: urls, isContainer: isContainer, language: language))
        }

        if !menu.favorites.isEmpty && !menu.sections.isEmpty {
            root.addItem(.separator())
        }

        if !menu.sections.isEmpty {
            let assistantItem = NSMenuItem(title: brandTitle, action: nil, keyEquivalent: "")
            assistantItem.image = artwork.brandImage(pointSize: 16, language: language)
            let submenu = buildSubmenu(
                sections: menu.sections,
                urls: urls,
                isContainer: isContainer,
                language: language
            )
            root.addItem(assistantItem)
            root.setSubmenu(submenu, for: assistantItem)
        }
        return root
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        finderLog.info(
            "Performing menu action tag=\(sender.tag, privacy: .public) title=\(sender.title, privacy: .private)"
        )
        guard let context = menuActionContexts[sender.tag] else {
            finderLog.error("Missing action context for menu tag \(sender.tag, privacy: .public)")
            return
        }

        guard let url = SharedPreferences.executionURL(
            actionID: context.action.id,
            urls: context.urls,
            isContainer: context.isContainer
        ) else {
            Self.showError(L10n.tr("无法执行动作"), detail: L10n.tr("执行请求无效。"))
            return
        }
        let openConfiguration = NSWorkspace.OpenConfiguration()
        openConfiguration.activates = false
        openConfiguration.hides = false
        openConfiguration.addsToRecentItems = false
        openConfiguration.allowsRunningApplicationSubstitution = false

        let applicationURL = Bundle(for: FinderSync.self).bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard applicationURL.pathExtension == "app" else {
            SharedPreferences.discardExecutionRequest(from: url)
            Self.showError(L10n.tr("无法执行动作"), detail: L10n.tr("无法定位右键助手主程序。"))
            return
        }

        NSWorkspace.shared.open(
            [url],
            withApplicationAt: applicationURL,
            configuration: openConfiguration
        ) { application, error in
            guard error == nil, application != nil else {
                SharedPreferences.discardExecutionRequest(from: url)
                Self.showError(L10n.tr("无法执行动作"), detail: L10n.tr("右键助手主程序未安装或无法启动。"))
                return
            }
        }
    }

    private func buildSubmenu(
        sections: [ActionMenu.Section],
        urls: [URL],
        isContainer: Bool,
        language: AppLanguage
    ) -> NSMenu {
        let submenu = NSMenu(title: L10n.text("右键助手", language: language))
        for (index, section) in sections.enumerated() {
            if index > 0 { submenu.addItem(.separator()) }
            if let group = section.group {
                let groupTitle = group.displayTitle(language: language)
                let groupItem = NSMenuItem(title: groupTitle, action: nil, keyEquivalent: "")
                groupItem.image = artwork.symbolImage(
                    named: group.symbolName,
                    fallbackName: "folder.fill",
                    description: groupTitle
                )
                groupItem.isEnabled = false
                submenu.addItem(groupItem)
            }
            for action in section.actions {
                submenu.addItem(menuItem(for: action, urls: urls, isContainer: isContainer, language: language))
            }
        }
        return submenu
    }

    private func menuItem(
        for action: ConfiguredAction,
        urls: [URL],
        isContainer: Bool,
        language: AppLanguage
    ) -> NSMenuItem {
        let title = action.displayTitle(language: language)
        let item = NSMenuItem(title: title, action: #selector(performAction(_:)), keyEquivalent: "")
        // Finder owns the menu UI, but actions must be delivered back to this
        // extension instance. Without an explicit target Finder only dismisses
        // the menu and never enters the selector.
        item.target = self
        let tag = nextMenuActionTag
        nextMenuActionTag += 1
        menuActionContexts[tag] = MenuActionContext(action: action, urls: urls, isContainer: isContainer)
        item.tag = tag
        item.image = artwork.menuImage(for: action, description: title)
        return item
    }

    private func targetContext(for menuKind: FIMenuKind) -> (urls: [URL], isContainer: Bool) {
        if menuKind == .contextualMenuForContainer {
            return (controller.targetedURL().map { [$0] } ?? [], true)
        }
        if menuKind == .contextualMenuForSidebar {
            return (controller.targetedURL().map { [$0] } ?? [], false)
        }
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return (selected, false)
        }
        if let targeted = controller.targetedURL() {
            return ([targeted], menuKind == .toolbarItemMenu)
        }
        return ([], menuKind == .toolbarItemMenu)
    }

    private static func showError(_ message: String, detail: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = message
            alert.informativeText = detail
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}
