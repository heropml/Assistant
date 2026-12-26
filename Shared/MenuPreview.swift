import Foundation

enum MenuPreviewExclusion: Equatable, Sendable {
    case disabled
    case noSelection
    case containerNotAllowed
    case filesNotAllowed
    case foldersNotAllowed
    case extensionMismatch([String])
    case tooFewItems(Int)
    case tooManyItems(Int)
    case pathMismatch([String])
    case needsRealSample

    var description: String {
        switch self {
        case .disabled:
            L10n.tr("动作已禁用")
        case .noSelection:
            L10n.tr("尚未选择样例")
        case .containerNotAllowed:
            L10n.tr("不在文件夹空白处显示")
        case .filesNotAllowed:
            L10n.tr("不支持所选文件")
        case .foldersNotAllowed:
            L10n.tr("不支持所选文件夹")
        case .extensionMismatch(let extensions):
            L10n.tr("文件扩展名需为：%@", extensions.joined(separator: ", "))
        case .tooFewItems(let count):
            L10n.tr("至少需要选择 %@ 个项目", String(count))
        case .tooManyItems(let count):
            L10n.tr("最多允许选择 %@ 个项目", String(count))
        case .needsRealSample:
            L10n.tr("有目录限制，请拖入真实样例核对。")
        case .pathMismatch(let prefixes):
            L10n.tr("项目需位于以下目录内：%@", prefixes.joined(separator: ", "))
        }
    }
}

enum MenuExample: String, CaseIterable, Identifiable {
    case markdown, image, multiple, folder, background

    var id: String { rawValue }

    var title: String {
        switch self {
        case .markdown: "Markdown"
        case .image: "PNG"
        case .multiple: "2 × JPG"
        case .folder: L10n.tr("单个文件夹")
        case .background: L10n.tr("空白处")
        }
    }

    var symbol: String {
        switch self {
        case .markdown: "doc.text"
        case .image: "photo"
        case .multiple: "photo.on.rectangle"
        case .folder: "folder"
        case .background: "cursorarrow.click.2"
        }
    }

    var context: ActionMatchContext {
        let items: [ActionMatchContext.Item]
        switch self {
        case .markdown: items = [.init(isDirectory: false, fileExtension: "md")]
        case .image: items = [.init(isDirectory: false, fileExtension: "png")]
        case .multiple: items = Array(repeating: .init(isDirectory: false, fileExtension: "jpg"), count: 2)
        case .folder, .background: items = [.init(isDirectory: true, fileExtension: "")]
        }
        return ActionMatchContext(exampleItems: items, isContainer: self == .background)
    }
}

struct MenuPreviewSnapshot {
    struct HiddenAction: Identifiable {
        let action: ConfiguredAction
        let reasons: [MenuPreviewExclusion]
        var id: String { action.id }
    }

    let menu: ActionMenu
    let hiddenActions: [HiddenAction]

    init(configuration: AssistantConfiguration, urls: [URL], isContainer: Bool) {
        self.init(configuration: configuration, context: ActionMatchContext(urls: urls, isContainer: isContainer))
    }

    init(configuration: AssistantConfiguration, context: ActionMatchContext) {
        menu = ActionMenu(configuration: configuration, context: context)
        let applicableIDs = Set(menu.favorites.map(\.id) + menu.sections.flatMap { $0.actions.map(\.id) })
        hiddenActions = configuration.actions.compactMap { action in
            guard !applicableIDs.contains(action.id) else { return nil }
            return HiddenAction(action: action, reasons: Self.exclusions(for: action, context: context))
        }
    }

    private static func exclusions(for action: ConfiguredAction, context: ActionMatchContext) -> [MenuPreviewExclusion] {
        guard action.isEnabled else { return [.disabled] }
        guard context.count > 0 else { return [.noSelection] }
        let limit = context.isContainer ? 1 : SharedPreferences.maximumExecutionTargets
        if context.count > limit { return [.tooManyItems(limit)] }
        let conditions = action.conditions
        var reasons: [MenuPreviewExclusion] = []

        // Evaluate each restriction through the same matcher instead of duplicating
        // extension/path matching or its special rules for folder background menus.
        if !ActionConditions(allowsContainer: conditions.allowsContainer).matches(context: context) {
            reasons.append(.containerNotAllowed)
        }
        if !ActionConditions(allowsFiles: conditions.allowsFiles).matches(context: context) {
            reasons.append(.filesNotAllowed)
        }
        if !ActionConditions(allowsFolders: conditions.allowsFolders).matches(context: context) {
            reasons.append(.foldersNotAllowed)
        }
        if !ActionConditions(fileExtensions: conditions.fileExtensions).matches(context: context) {
            reasons.append(.extensionMismatch(conditions.fileExtensions))
        }
        if !ActionConditions(minimumSelectionCount: conditions.minimumSelectionCount).matches(context: context) {
            reasons.append(.tooFewItems(conditions.minimumSelectionCount))
        }
        if !ActionConditions(maximumSelectionCount: conditions.maximumSelectionCount).matches(context: context),
           let maximum = conditions.maximumSelectionCount {
            reasons.append(.tooManyItems(maximum))
        }
        if !ActionConditions(pathPrefixes: conditions.pathPrefixes).matches(context: context) {
            reasons.append(context.isExample ? .needsRealSample : .pathMismatch(conditions.pathPrefixes))
        }
        return reasons
    }
}
