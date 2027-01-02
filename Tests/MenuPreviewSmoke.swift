import AppKit
import SwiftUI

@main
struct MenuPreviewSmoke {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AssistantMenuPreview-\(UUID().uuidString)")
        let directory = root.appendingPathComponent("samples")
        let sibling = root.appendingPathComponent("samples-other")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let markdown = directory.appendingPathComponent("Readme.MD")
        let text = directory.appendingPathComponent("notes.txt")
        let outside = sibling.appendingPathComponent("other.md")
        for url in [markdown, text, outside] { try Data().write(to: url) }
        let alias = root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: directory)

        testSkinArtwork()
        testAppearanceThumbnails()
        testColorModes()
        testMenuOrdering(markdown)
        testExamples()
        testSelectionLimit(markdown)
        testExclusions(directory: directory, markdown: markdown, text: text, outside: outside, alias: alias)
        testVisibilityMatchesFinder(urls: [markdown, text, directory])
        print("菜单预览测试通过（四套外观、三种明暗模式、图标与回退、收藏上限、分组顺序、隐藏原因及真实匹配规则一致性）")
    }

    @MainActor
    private static func testAppearanceThumbnails() {
        var previews = Set<Data>()
        let skins = [ColorScheme.light, .dark].flatMap { scheme in
            AssistantSkin.allCases.map { AppearanceThumbnail.skin($0, scheme) }
        }
        for thumbnail in skins + AssistantColorMode.allCases.map(AppearanceThumbnail.mode) {
            let image = thumbnail.image
            precondition(image.size == NSSize(width: 28, height: 16))
            precondition(!image.isTemplate)
            precondition(image === thumbnail.image)
            guard let data = image.tiffRepresentation else { preconditionFailure("缩略图渲染失败") }
            precondition(previews.insert(data).inserted, "缩略图重复：\(thumbnail)")
        }
    }

    private static func testColorModes() {
        let suite = "AppearanceTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(AssistantColorMode.read(from: defaults) == .system)
        defaults.set("unknown", forKey: AssistantColorMode.preferenceKey)
        precondition(AssistantColorMode.read(from: defaults) == .system)
        precondition(AssistantColorMode.system.appearance == nil)
        precondition(AssistantColorMode.light.appearance?.name == .aqua)
        precondition(AssistantColorMode.dark.appearance?.name == .darkAqua)
        for skin in AssistantSkin.allCases {
            defaults.set(skin.rawValue, forKey: AssistantSkin.preferenceKey)
            for mode in [AssistantColorMode.light, .dark, .system] {
                defaults.set(mode.rawValue, forKey: AssistantColorMode.preferenceKey)
                precondition(AssistantColorMode.read(from: defaults) == mode)
                precondition(AssistantSkin.read(from: defaults) == skin)
            }
        }
    }

    private static func testSkinArtwork() {
        let suite = "SkinTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let skins = AssistantSkin.allCases
        precondition(skins == [.moonlight, .aurora, .pine, .sunset])
        precondition(Set(skins.map(\.menuMark)).count == skins.count)
        precondition(Set(skins.map(\.iconName)).count == skins.count)
        precondition(AssistantSkin.read(from: defaults) == .moonlight)
        defaults.set("unknown", forKey: AssistantSkin.preferenceKey)
        precondition(AssistantSkin.read(from: defaults) == .moonlight)
        let actions = AssistantConfiguration.defaultValue.actions
        precondition(actions.compactMap(\.auroraIconName) == ["ActionCopyPath", "ActionNewTextFile", "ActionTerminal"])
        var custom = actions[0]
        custom.symbolName = "star"
        precondition(custom.auroraIconName == nil)
        let terminal = actions.first { $0.id == "terminal.system" }!
        var thirdParty = ConfiguredAction(kind: .application, title: "App", targetPath: "/Applications")
        let application = ActionIconSource.application(URL(fileURLWithPath: "/Applications", isDirectory: true))
        var invalidTerminal = terminal
        invalidTerminal.symbolName = "nonexistent.symbol.test"
        for skin in skins + [.moonlight] {
            defaults.set(skin.rawValue, forKey: AssistantSkin.preferenceKey)
            let renderer = MenuArtwork(skin: AssistantSkin.read(from: defaults))
            precondition(renderer.skin == skin)
            precondition(custom.iconSource(for: skin) == .symbol("star"))
            precondition(terminal.iconSource(for: skin) == (skin == .aurora ? .illustration("ActionTerminal") : .symbol("terminal")))
            thirdParty.symbolName = " "
            precondition(thirdParty.iconSource(for: skin) == application)
            thirdParty.symbolName = "  star "
            precondition(thirdParty.iconSource(for: skin) == .symbol("star"))
            let isTemplate = skin == .moonlight
            precondition(skin.symbolPalette.isEmpty == isTemplate)
            for action in actions + [custom, invalidTerminal, thirdParty] {
                let icon = renderer.menuImage(for: action, description: action.title)
                precondition(icon?.isTemplate == isTemplate, "图标外观不符 \(action.title)")
                precondition(icon?.size == NSSize(width: 16, height: 16))
                precondition(icon === renderer.menuImage(for: action, description: action.title))
            }
            precondition(renderer.brandImage(pointSize: 20, language: .english).isTemplate == isTemplate)
            precondition(renderer.symbolImage(named: "invalid-symbol", fallbackName: "folder.fill",
                                               description: "group")?.isTemplate == isTemplate)
        }
    }

    private static func testExamples() {
        let configuration = AssistantConfiguration.defaultValue
        for example in MenuExample.allCases {
            let preview = MenuPreviewSnapshot(configuration: configuration, context: example.context)
            let expectedCount = switch example {
            case .markdown, .image, .multiple: 4
            case .folder: 6
            case .background: 5
            }
            precondition(preview.menu.visibleCount == expectedCount)
            precondition(preview.hiddenActions.allSatisfy { !$0.reasons.isEmpty })
        }
        let pair = ActionConditions(fileExtensions: ["JPG"], minimumSelectionCount: 2, maximumSelectionCount: 2)
        precondition(pair.matches(context: MenuExample.multiple.context))
        precondition(!pair.matches(context: MenuExample.image.context))
        precondition(ActionConditions(pathPrefixes: ["/"]).matches(context: MenuExample.markdown.context))
        let scoped = ConfiguredAction(kind: .shell, title: "Scoped", conditions: ActionConditions(pathPrefixes: ["/tmp"]))
        let preview = MenuPreviewSnapshot(
            configuration: AssistantConfiguration(actions: [scoped], groups: []), context: MenuExample.folder.context
        )
        precondition(preview.hiddenActions.first?.reasons == [.needsRealSample])
    }

    private static func testSelectionLimit(_ file: URL) {
        let limit = SharedPreferences.maximumExecutionTargets
        let items = Array(repeating: ActionMatchContext.Item(isDirectory: false, fileExtension: "md"), count: limit)
        let context = ActionMatchContext(exampleItems: items, isContainer: false)
        precondition(ActionMenu(configuration: .defaultValue, context: context).visibleCount == 4)
        let urls = Array(repeating: file, count: limit + 1)
        let preview = MenuPreviewSnapshot(configuration: .defaultValue, urls: urls, isContainer: false)
        precondition(preview.menu.visibleCount == 0)
        precondition(preview.hiddenActions.allSatisfy { $0.reasons == [.tooManyItems(limit)] })
        let suite = "com.local.RightClickAssistant.preview-limit.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(SharedPreferences.executionURL(
            actionID: "builtin.copyPath", urls: urls, isContainer: false, defaults: defaults
        ) == nil)
    }

    private static func testMenuOrdering(_ file: URL) {
        let group = ActionGroup(id: "files", title: "文件")
        let actions = (0..<8).map {
            ConfiguredAction(id: "action-\($0)", kind: .shell, title: "Action \($0)", isFavorite: true, groupID: group.id)
        } + [ConfiguredAction(id: "ungrouped", kind: .shell, title: "Ungrouped")]
        var configuration = AssistantConfiguration(actions: actions, groups: [group])
        var preview = MenuPreviewSnapshot(configuration: configuration, urls: [file], isContainer: false)
        precondition(preview.menu.favorites.map(\.id) == Array(actions.prefix(6)).map(\.id))
        precondition(preview.menu.sections.count == 2)
        precondition(preview.menu.sections[0].group == group)
        precondition(preview.menu.sections[0].actions.map(\.id) == ["action-6", "action-7"])
        precondition(preview.menu.sections[1].group == nil)
        precondition(preview.menu.sections[1].actions.map(\.id) == ["ungrouped"])
        precondition(preview.menu.visibleCount == 9 && preview.hiddenActions.isEmpty)

        configuration.showsFavoritesAtTopLevel = false
        preview = MenuPreviewSnapshot(configuration: configuration, urls: [file], isContainer: false)
        precondition(preview.menu.favorites.isEmpty)
        precondition(preview.menu.sections[0].actions.count == 8)
    }

    private static func testExclusions(directory: URL, markdown: URL, text: URL, outside: URL, alias: URL) {
        var action = ConfiguredAction(kind: .shell, title: "Restricted", conditions: ActionConditions(
            allowsFiles: false,
            allowsFolders: false,
            allowsContainer: false,
            fileExtensions: ["md"],
            minimumSelectionCount: 2,
            maximumSelectionCount: 2,
            pathPrefixes: [directory.path]
        ))
        func preview(_ urls: [URL], container: Bool = false) -> MenuPreviewSnapshot {
            MenuPreviewSnapshot(configuration: AssistantConfiguration(actions: [action], groups: []), urls: urls, isContainer: container)
        }
        precondition(preview([text]).hiddenActions[0].reasons == [.filesNotAllowed, .extensionMismatch(["md"]), .tooFewItems(2)])
        precondition(preview([directory]).hiddenActions[0].reasons == [.foldersNotAllowed, .tooFewItems(2)])
        precondition(preview([directory], container: true).hiddenActions[0].reasons == [.containerNotAllowed])
        precondition(preview([outside]).hiddenActions[0].reasons.contains(.pathMismatch([directory.path])))
        precondition(preview([markdown, text, directory]).hiddenActions[0].reasons.contains(.tooManyItems(2)))

        action.isEnabled = false
        precondition(preview([text]).hiddenActions[0].reasons == [.disabled])
        action.isEnabled = true
        precondition(preview([]).hiddenActions[0].reasons == [.noSelection])

        action.conditions = ActionConditions(fileExtensions: ["md"], pathPrefixes: [directory.path])
        precondition(preview([markdown]).menu.visibleCount == 1, "扩展名匹配应忽略大小写")
        precondition(preview([alias.appendingPathComponent("Readme.MD")]).menu.visibleCount == 1, "预览需沿用真实路径解析")
        precondition(preview([outside]).hiddenActions[0].reasons == [.pathMismatch([directory.path])], "相同前缀的兄弟目录不匹配")
        precondition(preview([directory], container: true).menu.visibleCount == 1, "文件夹空白处忽略文件扩展名")
    }

    private static func testVisibilityMatchesFinder(urls: [URL]) {
        let conditionSets = [
            ActionConditions(),
            ActionConditions(allowsFiles: false),
            ActionConditions(allowsFolders: false),
            ActionConditions(allowsContainer: false),
            ActionConditions(fileExtensions: ["txt"]),
            ActionConditions(minimumSelectionCount: 2),
            ActionConditions(maximumSelectionCount: 1),
            ActionConditions(pathPrefixes: ["/definitely-not-the-sample-directory"])
        ]
        let actions = conditionSets.enumerated().map { index, conditions in
            ConfiguredAction(id: "condition-\(index)", kind: .shell, title: "Condition \(index)", conditions: conditions)
        }
        let configuration = AssistantConfiguration(actions: actions, groups: [])
        for samples in [urls, [urls[0]], [urls[2]], []] {
            for container in [false, true] {
                let context = ActionMatchContext(urls: samples, isContainer: container)
                let applicable = actions.filter { $0.isEnabled && $0.conditions.matches(context: context) }
                let preview = MenuPreviewSnapshot(configuration: configuration, urls: samples, isContainer: container)
                precondition(preview.menu.sections.flatMap(\.actions).map(\.id) == applicable.map(\.id))
                precondition(preview.hiddenActions.allSatisfy { !$0.reasons.isEmpty })
                precondition(preview.menu.visibleCount + preview.hiddenActions.count == actions.count)
            }
        }
    }
}
