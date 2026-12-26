import AppKit
import Foundation

enum ActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case builtIn
    case application
    case terminal
    case directory
    case template
    case shell
    case appleScript

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtIn: L10n.tr("基础动作")
        case .application: L10n.tr("应用")
        case .terminal: L10n.tr("终端")
        case .directory: L10n.tr("常用目录")
        case .template: L10n.tr("文件模板")
        case .shell: "Shell"
        case .appleScript: "AppleScript"
        }
    }

    var symbolName: String {
        switch self {
        case .builtIn: "cursorarrow.click.2"
        case .application: "app"
        case .terminal: "apple.terminal"
        case .directory: "folder"
        case .template: "doc.badge.plus"
        case .shell: "chevron.left.forwardslash.chevron.right"
        case .appleScript: "applescript"
        }
    }
}

enum BuiltInOperation: String, Codable, Sendable {
    case copyPath
    case copyName
    case cut
    case paste

    var defaultTitle: String {
        switch self {
        case .copyPath: "复制路径"
        case .copyName: "复制文件名"
        case .cut: "剪切"
        case .paste: "粘贴已剪切项目"
        }
    }
}

enum PathCopyFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case absolute
    case shellQuoted
    case relative
    case fileURL
    case markdown
    case filenameWithoutExtension

    var id: String { rawValue }

    var title: String {
        switch self {
        case .absolute: L10n.tr("绝对路径")
        case .shellQuoted: L10n.tr("Shell 引号路径")
        case .relative: L10n.tr("相对路径")
        case .fileURL: L10n.tr("文件 URL")
        case .markdown: L10n.tr("Markdown 链接")
        case .filenameWithoutExtension: L10n.tr("无扩展名文件名")
        }
    }

    var detail: String {
        switch self {
        case .absolute: L10n.tr("复制所选项目的完整路径")
        case .shellQuoted: L10n.tr("使用单引号保护路径，可直接作为 Shell 参数")
        case .relative: L10n.tr("以所选项目所在目录的最近共同父目录为基准；单个项目以其父目录为基准")
        case .fileURL: L10n.tr("复制 file:// 链接，空格等特殊字符会进行 URL 编码")
        case .markdown: L10n.tr("以文件名作为文字，复制指向本地文件的 Markdown 链接")
        case .filenameWithoutExtension: L10n.tr("复制名称并移除最后一个扩展名，保留隐藏文件名")
        }
    }

    func text(for urls: [URL]) -> String {
        let baseComponents = self == .relative ? Self.commonParentComponents(for: urls) : []
        return urls.map { url in
            switch self {
            case .absolute:
                return url.path
            case .shellQuoted:
                return "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            case .relative:
                let components = url.standardizedFileURL.pathComponents.dropFirst(baseComponents.count)
                return components.isEmpty ? "." : components.joined(separator: "/")
            case .fileURL:
                return url.absoluteString
            case .markdown:
                let punctuation = CharacterSet(charactersIn: "\\`*_{}[]()#+-.!<>|~")
                let label = url.lastPathComponent.unicodeScalars.map { scalar -> String in
                    if CharacterSet.newlines.contains(scalar) { return " " }
                    return punctuation.contains(scalar) ? "\\" + String(scalar) : String(scalar)
                }.joined()
                // An angle-bracket destination also handles parentheses in filenames.
                let destination = url.absoluteString
                    .replacingOccurrences(of: "<", with: "%3C")
                    .replacingOccurrences(of: ">", with: "%3E")
                return "[\(label)](<\(destination)>)"
            case .filenameWithoutExtension:
                return url.deletingPathExtension().lastPathComponent
            }
        }.joined(separator: "\n")
    }

    private static func commonParentComponents(for urls: [URL]) -> [String] {
        guard let first = urls.first else { return [] }
        var common = first.standardizedFileURL.deletingLastPathComponent().pathComponents
        for url in urls.dropFirst() {
            let parent = url.standardizedFileURL.deletingLastPathComponent().pathComponents
            common = Array(zip(common, parent).prefix { $0 == $1 }.map(\.0))
        }
        return common
    }
}

// A menu evaluation shares metadata across every action. Path resolution is lazy
// because most actions have no path restrictions.
final class ActionMatchContext {
    struct Item {
        let isDirectory: Bool
        let fileExtension: String
    }

    let urls: [URL]
    let isContainer: Bool
    let isExample: Bool
    var count: Int { isExample ? items.count : urls.count }
    private let fileManager: FileManager
    private var resolvedPrefixes: [String: String] = [:]

    init(urls: [URL], isContainer: Bool, fileManager: FileManager = .default) {
        self.urls = urls
        self.isContainer = isContainer
        self.isExample = false
        self.fileManager = fileManager
    }

    init(exampleItems: [Item], isContainer: Bool) {
        self.urls = []
        self.isContainer = isContainer
        self.isExample = true
        self.fileManager = .default
        self.items = exampleItems
    }

    lazy var items: [Item] = urls.map { url in
        var directory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &directory)
        return Item(isDirectory: exists && directory.boolValue, fileExtension: url.pathExtension.lowercased())
    }

    lazy var resolvedPaths: [String] = urls.map {
        $0.standardizedFileURL.resolvingSymlinksInPath().path
    }

    func resolvedPrefix(_ rawPrefix: String) -> String {
        if let cached = resolvedPrefixes[rawPrefix] { return cached }
        let path = URL(fileURLWithPath: rawPrefix, isDirectory: true)
            .standardizedFileURL.resolvingSymlinksInPath().path
        resolvedPrefixes[rawPrefix] = path
        return path
    }
}

struct ActionConditions: Codable, Equatable, Sendable {
    var allowsFiles: Bool
    var allowsFolders: Bool
    var allowsContainer: Bool
    var fileExtensions: [String]
    var minimumSelectionCount: Int
    var maximumSelectionCount: Int?
    var pathPrefixes: [String]

    init(
        allowsFiles: Bool = true,
        allowsFolders: Bool = true,
        allowsContainer: Bool = true,
        fileExtensions: [String] = [],
        minimumSelectionCount: Int = 1,
        maximumSelectionCount: Int? = nil,
        pathPrefixes: [String] = []
    ) {
        self.allowsFiles = allowsFiles
        self.allowsFolders = allowsFolders
        self.allowsContainer = allowsContainer
        self.fileExtensions = Self.normalizeExtensions(fileExtensions)
        self.minimumSelectionCount = max(1, minimumSelectionCount)
        self.maximumSelectionCount = maximumSelectionCount
        self.pathPrefixes = pathPrefixes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        allowsFiles = try container.decodeIfPresent(Bool.self, forKey: .allowsFiles) ?? true
        allowsFolders = try container.decodeIfPresent(Bool.self, forKey: .allowsFolders) ?? true
        allowsContainer = try container.decodeIfPresent(Bool.self, forKey: .allowsContainer) ?? true
        fileExtensions = Self.normalizeExtensions(
            try container.decodeIfPresent([String].self, forKey: .fileExtensions) ?? []
        )
        minimumSelectionCount = max(1, try container.decodeIfPresent(Int.self, forKey: .minimumSelectionCount) ?? 1)
        maximumSelectionCount = try container.decodeIfPresent(Int.self, forKey: .maximumSelectionCount)
        pathPrefixes = try container.decodeIfPresent([String].self, forKey: .pathPrefixes) ?? []
    }

    func matches(urls: [URL], isContainer: Bool, fileManager: FileManager = .default) -> Bool {
        matches(context: ActionMatchContext(urls: urls, isContainer: isContainer, fileManager: fileManager))
    }

    func matches(context: ActionMatchContext) -> Bool {
        guard (1...SharedPreferences.maximumExecutionTargets).contains(context.count) else { return false }
        if context.isContainer {
            return context.count == 1 && allowsContainer && matchesPaths(context)
        }

        guard context.count >= minimumSelectionCount else { return false }
        if let maximumSelectionCount, context.count > maximumSelectionCount { return false }

        for item in context.items {
            if item.isDirectory {
                guard allowsFolders else { return false }
            } else {
                guard allowsFiles else { return false }
                if !fileExtensions.isEmpty {
                    guard fileExtensions.contains(item.fileExtension) else { return false }
                }
            }
        }
        return matchesPaths(context)
    }

    static func normalizeExtensions(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func matchesPaths(_ context: ActionMatchContext) -> Bool {
        guard !pathPrefixes.isEmpty else { return true }
        if context.isExample { return pathPrefixes.contains("/") }
        let prefixes = pathPrefixes.map { context.resolvedPrefix($0) }
        return context.resolvedPaths.allSatisfy { path in
            return prefixes.contains { prefix in
                if prefix == "/" {
                    return path.hasPrefix("/")
                }
                return path == prefix || path.hasPrefix(prefix + "/")
            }
        }
    }
}

struct ConfiguredAction: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var kind: ActionKind
    var title: String
    var symbolName: String
    var isEnabled: Bool
    var isFavorite: Bool
    var groupID: String?
    var conditions: ActionConditions

    var builtInOperation: BuiltInOperation?
    var pathCopyFormat: PathCopyFormat
    var targetPath: String?
    var bundleIdentifier: String?
    var templateExtension: String?
    var templateContent: String?
    /// Only templates with a pattern opt in to placeholder expansion.
    var templateNamePattern: String?
    var script: String?
    /// Seconds before a script's process group is stopped; nil uses the default.
    var scriptTimeout: Int?

    static let defaultScriptTimeout = 30
    static let scriptTimeoutRange = 1...3_600

    init(
        id: String = UUID().uuidString,
        kind: ActionKind,
        title: String,
        symbolName: String? = nil,
        isEnabled: Bool = true,
        isFavorite: Bool = false,
        groupID: String? = nil,
        conditions: ActionConditions = ActionConditions(),
        builtInOperation: BuiltInOperation? = nil,
        pathCopyFormat: PathCopyFormat = .absolute,
        targetPath: String? = nil,
        bundleIdentifier: String? = nil,
        templateExtension: String? = nil,
        templateContent: String? = nil,
        templateNamePattern: String? = nil,
        script: String? = nil,
        scriptTimeout: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.symbolName = symbolName ?? kind.symbolName
        self.isEnabled = isEnabled
        self.isFavorite = isFavorite
        self.groupID = groupID
        self.conditions = conditions
        self.builtInOperation = builtInOperation
        self.pathCopyFormat = pathCopyFormat
        self.targetPath = targetPath
        self.bundleIdentifier = bundleIdentifier
        self.templateExtension = templateExtension
        self.templateContent = templateContent
        self.templateNamePattern = templateNamePattern
        self.script = script
        self.scriptTimeout = scriptTimeout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try container.decode(ActionKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? kind.symbolName
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        groupID = try container.decodeIfPresent(String.self, forKey: .groupID)
        conditions = try container.decodeIfPresent(ActionConditions.self, forKey: .conditions) ?? ActionConditions()
        builtInOperation = try container.decodeIfPresent(BuiltInOperation.self, forKey: .builtInOperation)
        pathCopyFormat = try container.decodeIfPresent(PathCopyFormat.self, forKey: .pathCopyFormat) ?? .absolute
        targetPath = try container.decodeIfPresent(String.self, forKey: .targetPath)
        bundleIdentifier = try container.decodeIfPresent(String.self, forKey: .bundleIdentifier)
        templateExtension = try container.decodeIfPresent(String.self, forKey: .templateExtension)
        templateContent = try container.decodeIfPresent(String.self, forKey: .templateContent)
        templateNamePattern = try container.decodeIfPresent(String.self, forKey: .templateNamePattern)
        script = try container.decodeIfPresent(String.self, forKey: .script)
        scriptTimeout = try container.decodeIfPresent(Int.self, forKey: .scriptTimeout)
    }

    var detail: String {
        switch kind {
        case .builtIn:
            switch builtInOperation {
            case .copyPath: pathCopyFormat.detail
            case .copyName: L10n.tr("复制所选项目的名称")
            case .cut: L10n.tr("记录所选项目，稍后移动到目标文件夹")
            case .paste: L10n.tr("把已剪切项目移动到当前文件夹")
            case nil: L10n.tr("基础 Finder 动作")
            }
        case .application: targetPath ?? L10n.tr("选择一个应用")
        case .terminal: targetPath ?? L10n.tr("选择一个终端应用")
        case .directory: targetPath ?? L10n.tr("选择一个常用目录")
        case .template: L10n.tr("新建 .%@ 文件", String(describing: normalizedTemplateExtension))
        case .shell: L10n.tr("通过 zsh 执行；所选路径作为位置参数传入")
        case .appleScript: L10n.tr("通过 osascript 执行；所选路径作为参数传入")
        }
    }

    var effectiveScriptTimeout: Int {
        let range = Self.scriptTimeoutRange
        return min(max(scriptTimeout ?? Self.defaultScriptTimeout, range.lowerBound), range.upperBound)
    }

    var normalizedTemplateExtension: String {
        let value = (templateExtension ?? "txt").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.hasPrefix(".") ? String(value.dropFirst()) : value
    }

    /// Import and editing share structural checks. Files can live on an offline drive.
    var validationMessage: String? {
        func absolutePath(_ value: String) -> Bool {
            value.hasPrefix("/") && !value.contains("\0")
        }
        func unsafeComponent(_ value: String) -> Bool {
            value == "." || value == ".." || value.contains { "/\\:\0".contains($0) }
        }

        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return L10n.tr("菜单名称不能为空。") }
        if !conditions.allowsFiles && !conditions.allowsFolders && !conditions.allowsContainer {
            return L10n.tr("至少选择一种显示位置。")
        }
        if conditions.allowsFiles || conditions.allowsFolders,
           let maximum = conditions.maximumSelectionCount, maximum < conditions.minimumSelectionCount {
            return L10n.tr("最多选择数量不能小于最少选择数量。")
        }
        if !conditions.pathPrefixes.allSatisfy(absolutePath) { return L10n.tr("作用目录必须使用绝对路径。") }
        switch kind {
        case .builtIn:
            if builtInOperation == nil { return L10n.tr("缺少基础动作类型。") }
        case .application, .terminal:
            if let targetPath {
                if !absolutePath(targetPath) { return L10n.tr("请选择有效的应用。") }
            } else if (bundleIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.tr("请选择有效的应用。")
            }
        case .directory:
            if !absolutePath(targetPath ?? "") { return L10n.tr("请选择有效的常用目录。") }
        case .template:
            let stem = (templateNamePattern ?? title).trimmingCharacters(in: .whitespacesAndNewlines)
            if stem.isEmpty { return L10n.tr("模板文件名不能为空。") }
            if unsafeComponent(stem) { return L10n.tr("模板名称不能是 . 或 ..，也不能包含路径分隔符。") }
            if normalizedTemplateExtension.isEmpty { return L10n.tr("模板扩展名不能为空。") }
            if unsafeComponent(normalizedTemplateExtension) {
                return L10n.tr("模板扩展名不能是 . 或 ..，也不能包含路径分隔符。")
            }
        case .shell, .appleScript:
            if (script ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.tr("脚本内容不能为空。")
            }
            if script?.contains("\0") == true { return L10n.tr("脚本包含无效的空字符。") }
        }
        return nil
    }

    func installedApplicationURL(workspace: NSWorkspace = .shared) -> URL? {
        if let bundleIdentifier,
           let registeredURL = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return registeredURL
        }
        guard let targetPath else { return nil }
        return FileManager.default.fileExists(atPath: targetPath)
            ? URL(fileURLWithPath: targetPath, isDirectory: true)
            : nil
    }

    func matches(urls: [URL], isContainer: Bool) -> Bool {
        isEnabled && conditions.matches(urls: urls, isContainer: isContainer)
    }
}

struct ActionGroup: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var symbolName: String

    init(id: String = UUID().uuidString, title: String, symbolName: String = "folder") {
        self.id = id
        self.title = title
        self.symbolName = symbolName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try container.decode(String.self, forKey: .title)
        symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName) ?? "folder"
    }
}

struct AssistantConfiguration: Codable, Equatable, Sendable {
    static let currentVersion = 3
    static let maximumTopLevelFavorites = 6

    var version: Int
    var actions: [ConfiguredAction]
    var groups: [ActionGroup]
    var showsFavoritesAtTopLevel: Bool

    init(
        version: Int = currentVersion,
        actions: [ConfiguredAction],
        groups: [ActionGroup],
        showsFavoritesAtTopLevel: Bool = true
    ) {
        self.version = version
        self.actions = actions
        self.groups = groups
        self.showsFavoritesAtTopLevel = showsFavoritesAtTopLevel
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        // An explicit empty list is valid. A missing list must not replace the backup.
        actions = try container.decode([ConfiguredAction].self, forKey: .actions)
        groups = version < 3 && !container.contains(.groups)
            ? [] : try container.decode([ActionGroup].self, forKey: .groups)
        showsFavoritesAtTopLevel = try container.decodeIfPresent(Bool.self, forKey: .showsFavoritesAtTopLevel) ?? true
    }

    static var defaultValue: AssistantConfiguration {
        let files = ActionGroup(id: "files", title: "文件", symbolName: "folder.fill")
        let open = ActionGroup(id: "open", title: "打开方式", symbolName: "arrow.up.forward.app")
        return AssistantConfiguration(
            actions: [
                ConfiguredAction(
                    id: "builtin.copyPath",
                    kind: .builtIn,
                    title: "复制路径",
                    symbolName: "point.topleft.down.to.point.bottomright.curvepath",
                    isFavorite: true,
                    groupID: files.id,
                    builtInOperation: .copyPath
                ),
                ConfiguredAction(
                    id: "builtin.copyName",
                    kind: .builtIn,
                    title: "复制文件名",
                    symbolName: "doc.on.doc",
                    groupID: files.id,
                    builtInOperation: .copyName
                ),
                ConfiguredAction(
                    id: "builtin.cut",
                    kind: .builtIn,
                    title: "剪切",
                    symbolName: "scissors",
                    groupID: files.id,
                    conditions: ActionConditions(allowsContainer: false),
                    builtInOperation: .cut
                ),
                ConfiguredAction(
                    id: "builtin.paste",
                    kind: .builtIn,
                    title: "粘贴已剪切项目",
                    symbolName: "doc.on.clipboard",
                    groupID: files.id,
                    conditions: ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true),
                    builtInOperation: .paste
                ),
                ConfiguredAction(
                    id: "template.text",
                    kind: .template,
                    title: "新建文本文件",
                    symbolName: "doc.badge.plus",
                    isFavorite: true,
                    groupID: files.id,
                    conditions: ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true),
                    templateExtension: "txt",
                    templateContent: ""
                ),
                ConfiguredAction(
                    id: "terminal.system",
                    kind: .terminal,
                    title: "在终端打开",
                    symbolName: "apple.terminal",
                    isFavorite: true,
                    groupID: open.id,
                    targetPath: "/System/Applications/Utilities/Terminal.app",
                    bundleIdentifier: "com.apple.Terminal"
                )
            ],
            groups: [files, open]
        )
    }

    func normalized() -> AssistantConfiguration {
        var copy = self
        var seenActions = Set<String>()
        copy.actions = actions.filter { seenActions.insert($0.id).inserted }
        var seenGroups = Set<String>()
        copy.groups = groups.filter { seenGroups.insert($0.id).inserted }
        if version < 3,
           let filesGroupIndex = copy.groups.firstIndex(where: {
               $0.id == "files" && $0.symbolName == "doc.on.doc"
           }) {
            copy.groups[filesGroupIndex].symbolName = "folder.fill"
        }
        let validGroups = Set(copy.groups.map(\.id))
        for index in copy.actions.indices where copy.actions[index].groupID.map({ !validGroups.contains($0) }) == true {
            copy.actions[index].groupID = nil
        }
        copy.version = Self.currentVersion
        return copy
    }
}

/// Finder and the preview use the same ordering, including overflow favorites.
struct ActionMenu {
    struct Section: Identifiable {
        let group: ActionGroup?
        let actions: [ConfiguredAction]
        var id: String { group.map { "group:\($0.id)" } ?? "ungrouped" }
    }

    let favorites: [ConfiguredAction]
    let sections: [Section]
    var visibleCount: Int { favorites.count + sections.reduce(0) { $0 + $1.actions.count } }

    init(configuration: AssistantConfiguration, context: ActionMatchContext) {
        var topLevel: [ConfiguredAction] = []
        var grouped: [String?: [ConfiguredAction]] = [:]
        for action in configuration.actions where action.isEnabled && action.conditions.matches(context: context) {
            if configuration.showsFavoritesAtTopLevel && action.isFavorite
                && topLevel.count < AssistantConfiguration.maximumTopLevelFavorites {
                topLevel.append(action)
            } else {
                grouped[action.groupID, default: []].append(action)
            }
        }
        favorites = topLevel
        var sections = configuration.groups.compactMap { group in
            grouped[group.id].map { Section(group: group, actions: $0) }
        }
        if let ungrouped = grouped[nil] {
            sections.append(Section(group: nil, actions: ungrouped))
        }
        self.sections = sections
    }
}

enum ConfigurationLoadIssue: Equatable, Sendable {
    case corruptedData
    case unsupportedVersion(Int)

    fileprivate var persistedValue: String {
        switch self {
        case .corruptedData:
            return "corruptedData"
        case let .unsupportedVersion(version):
            return "unsupportedVersion:\(version)"
        }
    }
}

struct ConfigurationLoadResult: Equatable, Sendable {
    var configuration: AssistantConfiguration
    var issue: ConfigurationLoadIssue?
    var recoveredFromLastKnownGood: Bool
}

final class SharedConfigurationCache {
    private let defaults: UserDefaults
    private var configurationData: Data?
    private var backupData: Data?
    private var cached: AssistantConfiguration?

    init(defaults: UserDefaults = SharedPreferences.defaults) {
        self.defaults = defaults
    }

    func configuration() -> AssistantConfiguration {
        defaults.synchronize()
        let data = defaults.data(forKey: SharedPreferences.configurationKey)
        let backup = defaults.data(forKey: SharedPreferences.lastKnownGoodConfigurationKey)
        if let cached, data != nil, data == configurationData, backup == backupData { return cached }
        let configuration = SharedPreferences.configuration(defaults: defaults)
        // Keep the pre-load fingerprint. Recovery or another process may write
        // during loading; the next menu then reloads instead of caching stale data.
        configurationData = data
        backupData = backup
        cached = configuration
        return configuration
    }
}

enum ConfigurationTransfer {
    enum TransferError: LocalizedError {
        case unsupportedVersion(Int)
        case invalidConfiguration
        case invalidAction(String, String)

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let version): L10n.tr("无法导入版本 %@ 的配置，请使用兼容版本的右键助手。", String(describing: version))
            case .invalidConfiguration: L10n.tr("配置格式无效，或包含重复标识、空名称或无效分组。")
            case let .invalidAction(title, reason): L10n.tr("动作“%@”无效。%@", title, reason)
            }
        }
    }

    static func decode(_ data: Data) throws -> AssistantConfiguration {
        let decoder = JSONDecoder()
        let version = try decoder.decode(ConfigurationVersionEnvelope.self, from: data).version
        guard (1...AssistantConfiguration.currentVersion).contains(version) else {
            throw TransferError.unsupportedVersion(version)
        }
        let envelope = try decoder.decode(AssistantConfiguration.self, from: data)
        let groupIDs = Set(envelope.groups.map(\.id))
        guard Set(envelope.actions.map(\.id)).count == envelope.actions.count,
              groupIDs.count == envelope.groups.count,
              envelope.groups.allSatisfy({ !$0.id.isEmpty && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              envelope.actions.allSatisfy({ action in
                  !action.id.isEmpty && (action.groupID.map { groupIDs.contains($0) } ?? true)
              }) else { throw TransferError.invalidConfiguration }
        for action in envelope.actions {
            if let reason = action.validationMessage {
                throw TransferError.invalidAction(action.localizedTitle, reason)
            }
        }
        return envelope.normalized()
    }

    static func encode(_ configuration: AssistantConfiguration) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(configuration.normalized())
    }
}

struct ExecutionRequest: Codable, Equatable, Sendable {
    let id: String
    let actionID: String
    let paths: [String]
    let isContainer: Bool
    let createdAt: Date

    var urls: [URL] {
        paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }
}

enum SharedPreferences {
    static let suiteName = "com.local.RightClickAssistant.shared"
    static let configurationKey = "configurationV2"
    static let cutPathsKey = "cutPathsV2"
    static let cutBatchIDKey = "cutBatchIDV1"
    static let lastKnownGoodConfigurationKey = "configurationV2.lastKnownGood"
    static let configurationRecoveryDataKey = "configurationV2.recoveryData"
    static let previousConfigurationRecoveryDataKey = "configurationV2.previousRecoveryData"
    static let configurationLoadIssueKey = "configurationV2.loadIssue"

    private static let executionRequestKeyPrefix = "executionRequestV1."
    private static let executionRequestLifetime: TimeInterval = 30
    static let maximumExecutionTargets = 4_096

    private static let legacyEnabledActionIDsKey = "enabledActionIDs"
    private static let legacyOrderedActionIDsKey = "orderedActionIDs"
    private static let legacyApplicationActionsKey = "applicationActions"

    // Localized strings read the language from this suite on every lookup, so
    // create the UserDefaults object once instead of once per access.
    final class DefaultsBox: @unchecked Sendable {
        let value: UserDefaults
        init(_ value: UserDefaults) { self.value = value }
    }

    private static let sharedDefaults = DefaultsBox(UserDefaults(suiteName: suiteName) ?? .standard)

    static var defaults: UserDefaults { sharedDefaults.value }

    static func configuration(defaults: UserDefaults = defaults) -> AssistantConfiguration {
        loadConfiguration(defaults: defaults).configuration
    }

    static func loadConfiguration(defaults: UserDefaults = defaults) -> ConfigurationLoadResult {
        defaults.synchronize()
        let primary = defaults.object(forKey: configurationKey)
        // A backup can itself be damaged or from a newer app. Treat it like
        // the primary before deciding whether this is a first launch.
        guard let stored = primary ?? defaults.object(forKey: lastKnownGoodConfigurationKey) else {
            let migrated = migrateLegacy(defaults: defaults)
            rememberLastKnownGood(migrated, defaults: defaults)
            return ConfigurationLoadResult(
                configuration: migrated,
                issue: nil,
                recoveredFromLastKnownGood: false
            )
        }

        guard let data = stored as? Data else {
            let original = try? PropertyListSerialization.data(fromPropertyList: stored, format: .binary, options: 0)
            return recover(from: original, issue: .corruptedData, defaults: defaults)
        }
        do {
            if let version = newerVersion(in: data) {
                return recover(
                    from: data,
                    issue: .unsupportedVersion(version),
                    defaults: defaults
                )
            }
            let decoded = try JSONDecoder().decode(AssistantConfiguration.self, from: data)
            guard decoded.version > 0 else {
                return recover(from: data, issue: .corruptedData, defaults: defaults)
            }
            let normalized = decoded.normalized()
            if canPersistRecoveryState,
               primary == nil || normalized != decoded,
               let normalizedData = encoded(normalized) {
                defaults.set(normalizedData, forKey: configurationKey)
                defaults.synchronize()
            }
            rememberLastKnownGood(normalized, defaults: defaults)
            if canPersistRecoveryState {
                defaults.removeObject(forKey: configurationLoadIssueKey)
            }
            return ConfigurationLoadResult(
                configuration: normalized,
                issue: nil,
                recoveredFromLastKnownGood: primary == nil
            )
        } catch {
            return recover(from: data, issue: .corruptedData, defaults: defaults)
        }
    }

    private static func newerVersion(in data: Data) -> Int? {
        guard let version = try? JSONDecoder().decode(ConfigurationVersionEnvelope.self, from: data).version,
              version > AssistantConfiguration.currentVersion else { return nil }
        return version
    }

    static func encoded(_ configuration: AssistantConfiguration) -> Data? {
        try? JSONEncoder().encode(configuration.normalized())
    }

    @discardableResult
    static func saveConfiguration(
        _ configuration: AssistantConfiguration,
        defaults: UserDefaults = defaults,
        replacingAfterConfirmation: Bool = false
    ) -> Bool {
        // Another instance may have upgraded the on-disk configuration since launch.
        defaults.synchronize()
        if let stored = defaults.data(forKey: configurationKey) ?? defaults.data(forKey: lastKnownGoodConfigurationKey),
           let version = newerVersion(in: stored) {
            guard replacingAfterConfirmation else { return false }
            _ = recover(from: stored, issue: .unsupportedVersion(version), defaults: defaults)
        }
        guard let data = encoded(configuration) else { return false }
        defaults.set(data, forKey: configurationKey)
        defaults.set(data, forKey: lastKnownGoodConfigurationKey)
        defaults.removeObject(forKey: configurationLoadIssueKey)
        defaults.synchronize()
        return true
    }

    static func executionURL(
        actionID: String,
        urls: [URL],
        isContainer: Bool,
        defaults: UserDefaults = defaults,
        createdAt: Date = Date()
    ) -> URL? {
        guard !actionID.isEmpty, (1...maximumExecutionTargets).contains(urls.count),
              !isContainer || urls.count == 1 else { return nil }
        let paths = urls.map { $0.standardizedFileURL.path }
        guard zip(urls, paths).allSatisfy({ url, path in
                  url.isFileURL && path.hasPrefix("/") && !path.contains("\0")
              }) else {
            return nil
        }

        let requestID = UUID().uuidString
        let request = ExecutionRequest(
            id: requestID,
            actionID: actionID,
            paths: paths,
            isContainer: isContainer,
            createdAt: createdAt
        )
        guard let data = try? JSONEncoder().encode(request) else { return nil }
        purgeExpiredExecutionRequests(defaults: defaults, now: createdAt)
        defaults.set(data, forKey: executionRequestKeyPrefix + requestID)
        defaults.synchronize()

        var components = URLComponents()
        components.scheme = "rightclickassistant"
        components.host = "execute"
        components.queryItems = [URLQueryItem(name: "request", value: requestID)]
        return components.url
    }

    static func executionRequest(
        from url: URL,
        defaults: UserDefaults = defaults,
        now: Date = Date()
    ) -> ExecutionRequest? {
        defaults.synchronize()
        guard url.scheme == "rightclickassistant", url.host == "execute",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              queryItems.count == 1,
              queryItems[0].name == "request",
              let requestID = queryItems[0].value,
              UUID(uuidString: requestID) != nil else {
            return nil
        }

        let key = executionRequestKeyPrefix + requestID
        guard let data = defaults.data(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        defaults.synchronize()

        guard let request = try? JSONDecoder().decode(ExecutionRequest.self, from: data),
              request.id == requestID,
              !request.actionID.isEmpty,
              !request.paths.isEmpty,
              request.paths.count <= maximumExecutionTargets,
              !request.isContainer || request.paths.count == 1,
              request.paths.allSatisfy({ $0.hasPrefix("/") && !$0.contains("\0") }),
              now.timeIntervalSince(request.createdAt) >= -5,
              now.timeIntervalSince(request.createdAt) <= executionRequestLifetime else {
            return nil
        }
        return request
    }

    static func discardExecutionRequest(
        from url: URL,
        defaults: UserDefaults = defaults
    ) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let requestID = components.queryItems?.first(where: { $0.name == "request" })?.value,
              UUID(uuidString: requestID) != nil else { return }
        defaults.removeObject(forKey: executionRequestKeyPrefix + requestID)
        defaults.synchronize()
    }

    private static func purgeExpiredExecutionRequests(defaults: UserDefaults, now: Date) {
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(executionRequestKeyPrefix) {
            guard let data = value as? Data,
                  let request = try? JSONDecoder().decode(ExecutionRequest.self, from: data),
                  now.timeIntervalSince(request.createdAt) >= -5,
                  now.timeIntervalSince(request.createdAt) <= executionRequestLifetime else {
                defaults.removeObject(forKey: key)
                continue
            }
        }
    }

    private static func migrateLegacy(defaults: UserDefaults) -> AssistantConfiguration {
        var configuration = AssistantConfiguration.defaultValue
        let mapping = [
            "copyPath": "builtin.copyPath",
            "copyName": "builtin.copyName",
            "newTextFile": "template.text",
            "openInTerminal": "terminal.system"
        ]

        if let legacyOrder = defaults.stringArray(forKey: legacyOrderedActionIDsKey) {
            let orderedIDs = legacyOrder.compactMap { mapping[$0] }
            configuration.actions.sort { lhs, rhs in
                (orderedIDs.firstIndex(of: lhs.id) ?? Int.max) < (orderedIDs.firstIndex(of: rhs.id) ?? Int.max)
            }
        }

        if defaults.object(forKey: legacyEnabledActionIDsKey) != nil {
            let enabled = Set(defaults.stringArray(forKey: legacyEnabledActionIDsKey) ?? [])
            for index in configuration.actions.indices {
                let legacyID = mapping.first(where: { $0.value == configuration.actions[index].id })?.key
                configuration.actions[index].isEnabled = legacyID.map(enabled.contains) ?? false
            }
        }

        if let data = defaults.data(forKey: legacyApplicationActionsKey),
           let applications = try? JSONDecoder().decode([LegacyApplicationAction].self, from: data) {
            let openGroup = configuration.groups.first(where: { $0.id == "open" })?.id
            configuration.actions.append(contentsOf: applications.map {
                ConfiguredAction(
                    id: $0.id,
                    kind: .application,
                    title: $0.menuTitle,
                    symbolName: "app",
                    isEnabled: $0.isEnabled,
                    groupID: openGroup,
                    targetPath: $0.applicationPath,
                    bundleIdentifier: $0.bundleIdentifier
                )
            })
        }
        return configuration.normalized()
    }

    private static var canPersistRecoveryState: Bool {
        Bundle.main.bundleIdentifier != "com.local.RightClickAssistant.FinderExtension"
    }

    private static func rememberLastKnownGood(
        _ configuration: AssistantConfiguration,
        defaults: UserDefaults
    ) {
        guard canPersistRecoveryState, let data = encoded(configuration) else { return }
        defaults.set(data, forKey: lastKnownGoodConfigurationKey)
        defaults.synchronize()
    }

    private static func recover(
        from failedData: Data?,
        issue: ConfigurationLoadIssue,
        defaults: UserDefaults
    ) -> ConfigurationLoadResult {
        if canPersistRecoveryState, let failedData {
            if let currentRecovery = defaults.data(forKey: configurationRecoveryDataKey),
               currentRecovery != failedData {
                defaults.set(currentRecovery, forKey: previousConfigurationRecoveryDataKey)
            }
            defaults.set(failedData, forKey: configurationRecoveryDataKey)
            defaults.set(issue.persistedValue, forKey: configurationLoadIssueKey)
            defaults.synchronize()
        }

        if let lastKnownGoodData = defaults.data(forKey: lastKnownGoodConfigurationKey),
           let lastKnownGood = try? JSONDecoder().decode(AssistantConfiguration.self, from: lastKnownGoodData),
           (1...AssistantConfiguration.currentVersion).contains(lastKnownGood.version) {
            return ConfigurationLoadResult(
                configuration: lastKnownGood.normalized(),
                issue: issue,
                recoveredFromLastKnownGood: true
            )
        }

        return ConfigurationLoadResult(
            configuration: AssistantConfiguration(
                actions: [],
                groups: [],
                showsFavoritesAtTopLevel: false
            ),
            issue: issue,
            recoveredFromLastKnownGood: false
        )
    }
}

private struct ConfigurationVersionEnvelope: Decodable {
    let version: Int
}

private struct LegacyApplicationAction: Codable {
    let id: String
    let bundleIdentifier: String?
    let applicationPath: String
    let menuTitle: String
    let isEnabled: Bool
}

extension ConfiguredAction {
    var localizedTitle: String { displayTitle(language: .current) }

    private static func applicationName(for url: URL) -> String {
        let bundle = Bundle(url: url)
        return (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    static func applicationTitle(for url: URL, kind: ActionKind) -> String {
        let name = applicationName(for: url)
        return kind == .terminal ? "在 \(name) 打开" : "使用 \(name) 打开"
    }

    func displayTitle(language: AppLanguage) -> String {
        guard language != .simplifiedChinese else { return title }
        let standard: String?
        switch kind {
        case .builtIn:
            standard = builtInOperation?.defaultTitle
        case .terminal: standard = "在终端打开"
        case .application: standard = "使用应用打开"
        case .directory: standard = "打开常用目录"
        case .template:
            switch title {
            case "新建文本文件", "新建每日笔记", "新建 Markdown 文件", "新建 JSON 文件", "新建 YAML 文件",
                 "新建 Shell 文件", "新建 Python 文件", "新建 HTML 文件":
                standard = title
            default:
                standard = "新建文件"
            }
        case .shell: standard = "运行 Shell 脚本"
        case .appleScript: standard = "运行 AppleScript"
        }
        if title == standard { return L10n.text(title, language: language) }
        if (kind == .application || kind == .terminal), let targetPath,
           title.hasPrefix(kind == .terminal ? "在 " : "使用 "), title.hasSuffix(" 打开") {
            let url = URL(fileURLWithPath: targetPath, isDirectory: true)
            var name = url.deletingPathExtension().lastPathComponent
            let key = kind == .terminal ? "在 %@ 打开" : "使用 %@ 打开"
            // Avoid reading bundle metadata for the usual filename-based title.
            if title != L10n.text(key, arguments: [name], language: .simplifiedChinese) {
                name = Self.applicationName(for: url)
            }
            if title == L10n.text(key, arguments: [name], language: .simplifiedChinese) {
                return L10n.text(key, arguments: [name], language: language)
            }
        }
        if kind == .directory, let targetPath {
            let name = URL(fileURLWithPath: targetPath).lastPathComponent
            if title == "打开 \(name)" { return L10n.text("打开 %@", arguments: [name], language: language) }
        }
        return title
    }

    /// File name stem for a template action. It follows the title shown in
    /// `language`, so the English menu item "New Markdown File" creates
    /// "Markdown File.md" instead of the stored Chinese title's name.
    func templateFileBaseName(language: AppLanguage) -> String {
        let name = displayTitle(language: language).trimmingCharacters(in: .whitespacesAndNewlines)
        let stem: String
        if name.contains("新建") {
            // Match earlier releases, which removed "新建" anywhere in the title.
            stem = name.replacingOccurrences(of: "新建", with: "")
        } else if name.lowercased().hasPrefix("new ") {
            stem = String(name.dropFirst(4))
        } else {
            stem = name
        }
        return stem.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension ActionGroup {
    var localizedTitle: String { displayTitle(language: .current) }

    func displayTitle(language: AppLanguage) -> String {
        if (id == "files" && title == "文件") || (id == "open" && title == "打开方式") {
            return L10n.text(title, language: language)
        }
        return title
    }
}
