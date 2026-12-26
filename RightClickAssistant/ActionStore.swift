import AppKit
import Darwin
import Foundation

enum ActionFilter: Hashable {
    case all, enabled, favorites, disabled, group(String?)

    func includes(_ action: ConfiguredAction) -> Bool {
        switch self {
        case .all: true
        case .enabled: action.isEnabled
        case .favorites: action.isFavorite
        case .disabled: !action.isEnabled
        case .group(let id): action.groupID == id
        }
    }

    func title(in groups: [ActionGroup]) -> String {
        switch self {
        case .all: L10n.tr("全部动作")
        case .enabled: L10n.tr("已启用")
        case .favorites: L10n.tr("我的收藏")
        case .disabled: L10n.tr("已停用")
        case .group(let id): groups.first { $0.id == id }?.localizedTitle ?? L10n.tr("未分组")
        }
    }
}

struct ExecutionSession {
    private var activeIDs = Set<UUID>()
    private var exitsWhenIdle = false
    private(set) var pendingExitID: UUID?

    mutating func begin(terminateAfterExecution: Bool) -> UUID {
        pendingExitID = nil
        exitsWhenIdle = exitsWhenIdle || terminateAfterExecution
        let id = UUID()
        activeIDs.insert(id)
        return id
    }

    mutating func keepRunning() {
        pendingExitID = nil
        exitsWhenIdle = false
    }

    mutating func finish(_ id: UUID) -> Bool {
        guard activeIDs.remove(id) != nil, exitsWhenIdle, activeIDs.isEmpty else { return false }
        pendingExitID = id
        return true
    }
}

struct ActionExecution: Identifiable {
    enum Outcome: Equatable {
        case running, succeeded, failed(String)
    }

    let id: UUID
    let action: ConfiguredAction
    var title: String { action.localizedTitle }
    let startedAt = Date()
    var finishedAt: Date?
    var outcome: Outcome = .running

    var summary: String {
        switch outcome {
        case .running: L10n.tr("正在执行：%@", String(describing: title))
        case .succeeded: L10n.tr("已完成：%@", String(describing: title))
        case .failed: L10n.tr("执行失败：%@", String(describing: title))
        }
    }
}

// The host owns cut/paste. Separate locks let a new cut replace the clipboard
// during a long move, while allowing only one paste to consume a batch.
final class CutClipboard: @unchecked Sendable {
    struct Batch {
        let id: String?
        let paths: [String]
    }

    private let stateLock = NSLock()
    private let pasteLock = NSLock()

    func replace(paths: [String], defaults: UserDefaults) {
        stateLock.lock()
        defer { stateLock.unlock() }
        defaults.set(UUID().uuidString, forKey: SharedPreferences.cutBatchIDKey)
        defaults.set(paths, forKey: SharedPreferences.cutPathsKey)
        defaults.synchronize()
    }

    func snapshot(defaults: UserDefaults) -> Batch {
        stateLock.lock()
        defer { stateLock.unlock() }
        return Batch(
            id: defaults.string(forKey: SharedPreferences.cutBatchIDKey),
            paths: defaults.stringArray(forKey: SharedPreferences.cutPathsKey) ?? []
        )
    }

    func complete(_ batch: Batch, remaining: [String], defaults: UserDefaults) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard defaults.string(forKey: SharedPreferences.cutBatchIDKey) == batch.id else { return }
        defaults.set(remaining, forKey: SharedPreferences.cutPathsKey)
        defaults.synchronize()
    }

    func beginPaste() -> Bool { pasteLock.try() }
    func endPaste() { pasteLock.unlock() }
}

@MainActor
final class ActionStore: ObservableObject {
    @Published private(set) var configuration: AssistantConfiguration
    @Published private(set) var configurationLoadIssue: ConfigurationLoadIssue?
    @Published private(set) var recoveredConfigurationFromLastKnownGood: Bool
    @Published private(set) var executions: [ActionExecution] = []
    private var executionSession = ExecutionSession()
    // Show one alert at a time and summarize failures that arrive while it is
    // open instead of stacking alerts. Keep their text: failures raised before
    // an execution starts are not recorded in `executions`.
    private var isPresentingFailure = false
    private var suppressedFailures: [String] = []
    private static let summarizedFailureLimit = 5

    private let preferences: SharedPreferences.DefaultsBox
    private var defaults: UserDefaults { preferences.value }
    private var loadedConfigurationData: Data?

    init(defaults: UserDefaults = SharedPreferences.defaults) {
        preferences = SharedPreferences.DefaultsBox(defaults)
        let loadResult = SharedPreferences.loadConfiguration(defaults: defaults)
        configuration = loadResult.configuration
        configurationLoadIssue = loadResult.issue
        recoveredConfigurationFromLastKnownGood = loadResult.recoveredFromLastKnownGood
        loadedConfigurationData = defaults.data(forKey: SharedPreferences.configurationKey)
        if loadResult.issue == nil && defaults.object(forKey: SharedPreferences.configurationKey) == nil {
            save()
        }
    }

    var actions: [ConfiguredAction] { configuration.actions }
    var groups: [ActionGroup] { configuration.groups }
    var isConfigurationReadOnly: Bool {
        if case .unsupportedVersion = configurationLoadIssue { return true }
        return false
    }
    var runningExecutionCount: Int { executions.filter { $0.outcome == .running }.count }

    func keepRunning() {
        executionSession.keepRunning()
    }

    // Finder can launch a second copy of the host. Apply edits to the most
    // recently saved list, even when this window was already open.
    func refreshConfigurationIfNeeded() {
        defaults.synchronize()
        let data = defaults.data(forKey: SharedPreferences.configurationKey)
        guard data != loadedConfigurationData || data == nil || configurationLoadIssue != nil else { return }
        let result = SharedPreferences.loadConfiguration(defaults: defaults)
        configuration = result.configuration
        configurationLoadIssue = result.issue
        recoveredConfigurationFromLastKnownGood = result.recoveredFromLastKnownGood
        loadedConfigurationData = data
    }

    private func canEditConfiguration() -> Bool {
        refreshConfigurationIfNeeded()
        return !isConfigurationReadOnly
    }

    var hasCompatibleConfiguration: Bool {
        configurationLoadIssue == nil || recoveredConfigurationFromLastKnownGood
    }

    func exportConfigurationData(original: Bool = false) throws -> Data {
        refreshConfigurationIfNeeded()
        if original {
            guard isConfigurationReadOnly,
                  let data = defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) else {
                throw ConfigurationTransfer.TransferError.invalidConfiguration
            }
            return data
        }
        guard hasCompatibleConfiguration else { throw ConfigurationTransfer.TransferError.invalidConfiguration }
        return try ConfigurationTransfer.encode(configuration)
    }

    @discardableResult
    func importConfiguration(_ imported: AssistantConfiguration) -> Bool {
        configuration = imported.normalized()
        return save(replacingAfterConfirmation: true)
    }

    func actions(in filter: ActionFilter, matching search: String) -> [ConfiguredAction] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return actions.filter { action in
            guard filter.includes(action) else { return false }
            guard !query.isEmpty else { return true }
            let groupTitle = ActionFilter.group(action.groupID).title(in: groups)
            return action.localizedTitle.localizedStandardContains(query)
                || action.kind.title.localizedStandardContains(query)
                || groupTitle.localizedStandardContains(query)
                || action.conditions.fileExtensions.contains { ".\($0)".localizedStandardContains(query) }
                || (action.kind == .template && ".\(action.normalizedTemplateExtension)".localizedStandardContains(query))
                || (action.builtInOperation == .copyPath && action.pathCopyFormat.title.localizedStandardContains(query))
        }
    }

    func duplicateDraft(for action: ConfiguredAction) -> ConfiguredAction {
        var draft = action
        draft.id = UUID().uuidString
        draft.title = L10n.tr("%@ 副本", action.localizedTitle)
        draft.isFavorite = false
        return draft
    }

    @discardableResult
    func assign(actionID: String, toGroup groupID: String?) -> Bool {
        guard canEditConfiguration(),
              groupID == nil || groups.contains(where: { $0.id == groupID }),
              let index = actions.firstIndex(where: { $0.id == actionID }),
              actions[index].groupID != groupID else { return false }
        configuration.actions[index].groupID = groupID
        return save()
    }

    // An editor holds the exact record it opened. A missing original means
    // insert only, so saving a stale draft cannot revive a deleted record.
    @discardableResult
    func upsert(_ action: ConfiguredAction, replacing original: ConfiguredAction? = nil) -> Bool {
        guard canEditConfiguration(),
              action.groupID == nil || groups.contains(where: { $0.id == action.groupID }) else { return false }
        if let index = configuration.actions.firstIndex(where: { $0.id == action.id }) {
            guard configuration.actions[index] == original else { return false }
            configuration.actions[index] = action
        } else {
            guard original == nil else { return false }
            configuration.actions.append(action)
        }
        return save()
    }

    func setEnabled(_ enabled: Bool, for action: ConfiguredAction) {
        update(action.id) { $0.isEnabled = enabled }
    }

    func setFavorite(_ favorite: Bool, for action: ConfiguredAction) {
        update(action.id) { $0.isFavorite = favorite }
    }

    @discardableResult
    func remove(_ action: ConfiguredAction) -> Bool {
        guard canEditConfiguration(), let index = actions.firstIndex(of: action) else { return false }
        configuration.actions.remove(at: index)
        return save()
    }

    func move(_ action: ConfiguredAction, by offset: Int) {
        guard canEditConfiguration(), let source = configuration.actions.firstIndex(where: { $0.id == action.id }) else { return }
        let destination = source + offset
        guard configuration.actions.indices.contains(destination) else { return }
        configuration.actions.swapAt(source, destination)
        save()
    }

    func move(actionID: String, to targetID: String) {
        guard actionID != targetID, canEditConfiguration(),
              let source = configuration.actions.firstIndex(where: { $0.id == actionID }),
              let target = configuration.actions.firstIndex(where: { $0.id == targetID }) else { return }
        let action = configuration.actions.remove(at: source)
        configuration.actions.insert(action, at: target)
        save()
    }

    func canMove(_ action: ConfiguredAction, by offset: Int) -> Bool {
        guard let index = configuration.actions.firstIndex(where: { $0.id == action.id }) else { return false }
        return configuration.actions.indices.contains(index + offset)
    }

    func moveGroup(_ group: ActionGroup, by offset: Int) {
        guard canEditConfiguration(), let source = configuration.groups.firstIndex(where: { $0.id == group.id }) else { return }
        let destination = source + offset
        guard configuration.groups.indices.contains(destination) else { return }
        configuration.groups.swapAt(source, destination)
        save()
    }

    func moveGroup(groupID: String, to targetID: String) {
        guard groupID != targetID, canEditConfiguration(),
              let source = configuration.groups.firstIndex(where: { $0.id == groupID }),
              let target = configuration.groups.firstIndex(where: { $0.id == targetID }) else { return }
        let group = configuration.groups.remove(at: source)
        configuration.groups.insert(group, at: target)
        save()
    }

    func canMoveGroup(_ group: ActionGroup, by offset: Int) -> Bool {
        guard let index = configuration.groups.firstIndex(where: { $0.id == group.id }) else { return false }
        return configuration.groups.indices.contains(index + offset)
    }

    func saveGroup(_ group: ActionGroup, replacing original: ActionGroup?) -> Bool {
        guard canEditConfiguration(), !group.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if let index = configuration.groups.firstIndex(where: { $0.id == group.id }) {
            guard configuration.groups[index] == original else { return false }
            configuration.groups[index] = group
        } else {
            guard original == nil else { return false }
            configuration.groups.append(group)
        }
        return save()
    }

    @discardableResult
    func removeGroup(_ group: ActionGroup) -> Bool {
        guard canEditConfiguration(), let index = groups.firstIndex(of: group) else { return false }
        configuration.groups.remove(at: index)
        for index in configuration.actions.indices where configuration.actions[index].groupID == group.id {
            configuration.actions[index].groupID = nil
        }
        return save()
    }

    func setShowsFavoritesAtTopLevel(_ enabled: Bool) {
        guard canEditConfiguration() else { return }
        configuration.showsFavoritesAtTopLevel = enabled
        save()
    }

    func draft(for kind: ActionKind) -> ConfiguredAction {
        switch kind {
        case .builtIn:
            ConfiguredAction(kind: .builtIn, title: "新动作", builtInOperation: .copyPath)
        case .application:
            ConfiguredAction(kind: .application, title: "使用应用打开")
        case .terminal:
            ConfiguredAction(kind: .terminal, title: "在终端打开", symbolName: "apple.terminal")
        case .directory:
            ConfiguredAction(kind: .directory, title: "打开常用目录", symbolName: "folder")
        case .template:
            ConfiguredAction(
                kind: .template,
                title: "新建文件",
                symbolName: "doc.badge.plus",
                conditions: ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true),
                templateExtension: "txt",
                templateContent: ""
            )
        case .shell:
            ConfiguredAction(kind: .shell, title: "运行 Shell 脚本", script: "")
        case .appleScript:
            ConfiguredAction(kind: .appleScript, title: "运行 AppleScript", script: "")
        }
    }

    func action(fromApplicationURL url: URL, kind: ActionKind) -> ConfiguredAction {
        ConfiguredAction(
            kind: kind,
            title: ConfiguredAction.applicationTitle(for: url, kind: kind),
            symbolName: kind.symbolName,
            targetPath: url.path,
            bundleIdentifier: Bundle(url: url)?.bundleIdentifier
        )
    }

    func action(fromDirectoryURL url: URL) -> ConfiguredAction {
        ConfiguredAction(
            kind: .directory,
            title: "打开 \(url.lastPathComponent)",
            symbolName: "folder",
            targetPath: url.path
        )
    }

    func handleExecutionURL(_ url: URL, terminateAfterExecution: Bool) {
        let executionID = executionSession.begin(terminateAfterExecution: terminateAfterExecution)
        let prepared: (action: ConfiguredAction, urls: [URL])
        do {
            prepared = try HostActionExecutor.prepareExecution(from: url, defaults: defaults)
        } catch let error as HostActionExecutor.ExecutionError {
            if error != .invalidRequest {
                presentFailure(L10n.tr("无法执行动作"), detail: error.localizedDescription)
            }
            finishExecution(executionID)
            return
        } catch {
            finishExecution(executionID)
            return
        }
        executions.insert(ActionExecution(id: executionID, action: prepared.action), at: 0)
        if prepared.action.kind == .builtIn,
           prepared.action.builtInOperation == .copyPath
                || prepared.action.builtInOperation == .copyName {
            do {
                // NSPasteboard is an AppKit service and must be touched on the
                // main thread. The remaining actions stay off-main because
                // they can perform file I/O or launch external processes.
                try HostActionExecutor.execute(action: prepared.action, urls: prepared.urls, defaults: defaults)
            } catch {
                recordFailure(executionID, error: error)
                presentFailure(L10n.tr("动作执行失败"), detail: error.localizedDescription)
            }
            finishExecution(executionID)
            return
        }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { [preferences] in
                    try HostActionExecutor.execute(action: prepared.action, urls: prepared.urls, defaults: preferences.value)
                }.value
            } catch {
                recordFailure(executionID, error: error)
                presentFailure(L10n.tr("动作执行失败"), detail: error.localizedDescription)
            }
            finishExecution(executionID)
        }
    }

    private func recordFailure(_ id: UUID, error: Error) {
        guard let index = executions.firstIndex(where: { $0.id == id }) else { return }
        executions[index].outcome = .failed(error.localizedDescription)
    }

    private func finishExecution(_ id: UUID) {
        if let index = executions.firstIndex(where: { $0.id == id }) {
            var execution = executions.remove(at: index)
            if execution.outcome == .running { execution.outcome = .succeeded }
            execution.finishedAt = Date()
            executions.insert(execution, at: 0)
        }
        // Keep every running action, plus the twenty most recent completed results.
        var completedCount = 0
        executions = executions.filter {
            guard $0.finishedAt != nil else { return true }
            completedCount += 1
            return completedCount <= 20
        }
        guard executionSession.finish(id) else { return }
        // A synchronous action (e.g. Copy Path) can finish inside the first
        // launch event, before AppKit delivers the next queued Finder URL.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard self?.executionSession.pendingExitID == id,
                  NSApplication.shared.activationPolicy() != .regular else { return }
            NSApplication.shared.terminate(nil)
        }
    }

    private func update(_ id: String, change: (inout ConfiguredAction) -> Void) {
        guard canEditConfiguration(), let index = configuration.actions.firstIndex(where: { $0.id == id }) else { return }
        change(&configuration.actions[index])
        save()
    }

    @discardableResult
    private func save(replacingAfterConfirmation: Bool = false) -> Bool {
        configuration = configuration.normalized()
        guard SharedPreferences.saveConfiguration(
            configuration, defaults: defaults, replacingAfterConfirmation: replacingAfterConfirmation
        ) else {
            loadedConfigurationData = nil
            refreshConfigurationIfNeeded()
            return false
        }
        loadedConfigurationData = defaults.data(forKey: SharedPreferences.configurationKey)
        configurationLoadIssue = nil
        recoveredConfigurationFromLastKnownGood = false
        return true
    }

    private func presentFailure(_ message: String, detail: String) {
        guard !isPresentingFailure else {
            suppressedFailures.append(L10n.tr("%@：%@", message, detail))
            return
        }
        isPresentingFailure = true
        defer { isPresentingFailure = false }
        Self.showError(message, detail: detail)
        while !suppressedFailures.isEmpty {
            let failures = suppressedFailures
            suppressedFailures.removeAll()
            Self.showError(Self.suppressedFailureTitle(count: failures.count), detail: Self.summary(of: failures))
        }
    }

    private static func suppressedFailureTitle(count: Int) -> String {
        count == 1
            ? L10n.tr("另有 1 个动作执行失败")
            : L10n.tr("另有 %@ 个动作执行失败", String(describing: count))
    }

    private static func summary(of failures: [String]) -> String {
        var lines = Array(failures.prefix(summarizedFailureLimit))
        if failures.count > summarizedFailureLimit {
            lines.append(L10n.tr("……以及另外 %@ 个", String(describing: failures.count - summarizedFailureLimit)))
        }
        return lines.joined(separator: "\n")
    }

    private static func showError(_ message: String, detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.runModal()
    }
}

enum HostActionExecutor {
    private static let scriptOutputLimit = 64 * 1024
    private static let cutClipboard = CutClipboard()

    static func prepareExecution(
        from url: URL,
        defaults: UserDefaults
    ) throws -> (action: ConfiguredAction, urls: [URL]) {
        guard let request = SharedPreferences.executionRequest(from: url, defaults: defaults),
              let action = SharedPreferences.configuration(defaults: defaults).actions.first(where: {
                  $0.id == request.actionID
              }) else {
            throw ExecutionError.invalidRequest
        }
        try validateRequest(action: action, urls: request.urls, isContainer: request.isContainer)
        return (action, request.urls)
    }

    static func validateRequest(
        action: ConfiguredAction,
        urls: [URL],
        isContainer: Bool
    ) throws {
        guard action.isEnabled else { throw ExecutionError.actionDisabled }
        guard !urls.isEmpty,
              urls.allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") && !$0.path.contains("\0") }) else {
            throw ExecutionError.invalidRequest
        }

        let manager = FileManager.default
        guard urls.allSatisfy({ manager.fileExists(atPath: $0.path) }) else {
            throw ExecutionError.missingTarget
        }
        if isContainer {
            var isDirectory: ObjCBool = false
            guard urls.count == 1,
                  manager.fileExists(atPath: urls[0].path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw ExecutionError.invalidRequest
            }
        }

        guard action.conditions.matches(urls: urls, isContainer: isContainer, fileManager: manager) else {
            throw ExecutionError.conditionsNotMet
        }
    }

    static func execute(
        action: ConfiguredAction,
        urls: [URL],
        defaults: UserDefaults = SharedPreferences.defaults,
        revealCreatedFiles: Bool = true,
        scriptTimeout: DispatchTimeInterval? = nil,
        pasteboard: NSPasteboard? = nil
    ) throws {
        let scriptTimeout = scriptTimeout ?? .seconds(action.effectiveScriptTimeout)
        switch action.kind {
        case .builtIn:
            try executeBuiltIn(action, urls: urls, defaults: defaults, pasteboard: pasteboard)
        case .terminal:
            try openApplication(action, urls: [try workingDirectory(for: urls.first)])
        case .directory:
            guard let targetPath = action.targetPath else { throw ExecutionError.missingTarget }
            let target = try validatedDirectory(URL(fileURLWithPath: targetPath, isDirectory: true))
            guard NSWorkspace.shared.open(target) else { throw ExecutionError.openFailed }
        case .template:
            try createFile(
                from: action,
                in: try workingDirectory(for: urls.first),
                revealInFinder: revealCreatedFiles
            )
        case .shell:
            try runScript(
                action.script,
                executable: "/bin/zsh",
                arguments: shellArguments(action.script, urls: urls),
                urls: urls,
                timeout: scriptTimeout
            )
        case .appleScript:
            try runScript(
                action.script,
                executable: "/usr/bin/osascript",
                arguments: appleScriptArguments(action.script, urls: urls),
                urls: urls,
                timeout: scriptTimeout
            )
        case .application:
            try openApplication(action, urls: urls)
        }
    }

    private static func executeBuiltIn(
        _ action: ConfiguredAction,
        urls: [URL],
        defaults: UserDefaults,
        pasteboard: NSPasteboard?
    ) throws {
        switch action.builtInOperation {
        case .copyPath:
            try copy(action.pathCopyFormat.text(for: urls), to: pasteboard ?? .general)
        case .copyName:
            try copy(urls.map(\.lastPathComponent).joined(separator: "\n"), to: pasteboard ?? .general)
        case .cut:
            guard !urls.isEmpty else { throw ExecutionError.noSelection }
            cutClipboard.replace(paths: urls.map(\.path), defaults: defaults)
        case .paste:
            guard let firstURL = urls.first else {
                throw ExecutionError.noSelection
            }
            let destination = try workingDirectory(for: firstURL)
            try pasteCutItems(into: destination, defaults: defaults)
        case nil:
            break
        }
    }

    private static func copy(_ value: String, to pasteboard: NSPasteboard) throws {
        guard !value.isEmpty else { throw ExecutionError.noSelection }
        pasteboard.clearContents()
        guard pasteboard.setString(value, forType: .string) else {
            throw ExecutionError.pasteboardWriteFailed
        }
    }

    private static func pasteCutItems(into destination: URL, defaults: UserDefaults) throws {
        guard cutClipboard.beginPaste() else { throw ExecutionError.pasteInProgress }
        defer { cutClipboard.endPaste() }
        let batch = cutClipboard.snapshot(defaults: defaults)
        let paths = batch.paths
        guard !paths.isEmpty else { throw ExecutionError.nothingToPaste }
        let manager = FileManager.default
        var remaining: [String] = []
        var firstError: Error?

        for path in paths {
            let source = URL(fileURLWithPath: path)
            guard manager.fileExists(atPath: source.path) else {
                remaining.append(path)
                if firstError == nil { firstError = ExecutionError.missingCutItem(source.lastPathComponent) }
                continue
            }
            if source.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
                == destination.standardizedFileURL.resolvingSymlinksInPath() {
                continue
            }
            let target = availableURL(for: source.lastPathComponent, in: destination, manager: manager)
            do {
                try manager.moveItem(at: source, to: target)
            } catch {
                remaining.append(path)
                if firstError == nil { firstError = error }
            }
        }

        cutClipboard.complete(batch, remaining: remaining, defaults: defaults)
        if let firstError { throw firstError }
    }

    private static func createFile(
        from action: ConfiguredAction,
        in directory: URL,
        revealInFinder: Bool
    ) throws {
        let safeDirectory = try validatedDirectory(directory)
        let template = RenderedTemplate(action: action, folderName: safeDirectory.lastPathComponent)
        let manager = FileManager.default
        let contents = Data(template.content.utf8)
        let target: URL
        while true {
            let candidate = availableURL(for: template.fileName, in: safeDirectory, manager: manager)
            guard candidate.deletingLastPathComponent().standardizedFileURL == safeDirectory.standardizedFileURL else {
                throw ExecutionError.invalidFileName
            }
            do {
                try contents.write(to: candidate, options: .withoutOverwriting)
                target = candidate
                break
            } catch CocoaError.fileWriteFileExists {
                // Another action claimed this name after the availability check.
                continue
            }
        }
        if revealInFinder {
            NSWorkspace.shared.activateFileViewerSelecting([target])
        }
    }

    private static func openApplication(_ action: ConfiguredAction, urls: [URL]) throws {
        guard !urls.isEmpty else { throw ExecutionError.noSelection }
        guard let applicationURL = action.installedApplicationURL() else { throw ExecutionError.missingTarget }
        let semaphore = DispatchSemaphore(value: 0)
        let errorBox = ErrorBox()
        NSWorkspace.shared.open(
            urls,
            withApplicationAt: applicationURL,
            configuration: NSWorkspace.OpenConfiguration()
        ) { application, error in
            errorBox.set(error ?? (application != nil ? nil : ExecutionError.openFailed))
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + .seconds(30)) == .success else {
            throw ExecutionError.openTimedOut
        }
        if let receivedError = errorBox.get() { throw receivedError }
    }

    private static func runScript(
        _ script: String?,
        executable: String,
        arguments: [String],
        urls: [URL],
        timeout: DispatchTimeInterval
    ) throws {
        guard let script, !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ExecutionError.emptyScript
        }
        let workingDirectory = try workingDirectory(for: urls.first)
        var environment = ProcessInfo.processInfo.environment
        environment["RCA_DIRECTORY"] = workingDirectory.path
        environment["RCA_TARGETS"] = urls.map(\.path).joined(separator: "\n")

        let pipe = try makeOutputPipe()
        let collector = BoundedOutputCollector(limit: scriptOutputLimit)
        defer {
            try? pipe.read.close()
            try? pipe.write.close()
        }
        let readFileDescriptor = pipe.read.fileDescriptor
        let writeFileDescriptor = pipe.write.fileDescriptor
        try configurePipeDescriptor(readFileDescriptor, nonBlocking: true)
        try configurePipeDescriptor(writeFileDescriptor, nonBlocking: false)

        let processID = try spawnScriptProcess(
            executable: executable,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory,
            outputFileDescriptor: writeFileDescriptor
        )
        try? pipe.write.close()

        let startedAt = DispatchTime.now()
        let deadline = startedAt + timeout
        var status: Int32 = 0
        var outputReachedEnd = false
        while true {
            if !outputReachedEnd {
                do {
                    outputReachedEnd = try drainAvailableOutput(
                        from: readFileDescriptor,
                        into: collector
                    )
                } catch {
                    terminateProcessGroup(rootPID: processID)
                    reapProcess(processID)
                    throw error
                }
            }

            let waitResult = waitpid(processID, &status, WNOHANG)
            if waitResult == processID {
                if !outputReachedEnd {
                    _ = try drainAvailableOutput(from: readFileDescriptor, into: collector)
                }
                break
            }
            if waitResult == -1 {
                if errno == EINTR { continue }
                let errorCode = errno
                throw ExecutionError.processWaitFailed(errorCode)
            }

            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadline.uptimeNanoseconds {
                terminateProcessGroup(rootPID: processID)
                reapProcess(processID)
                if !outputReachedEnd {
                    _ = try? drainAvailableOutput(from: readFileDescriptor, into: collector)
                }
                let limit = deadline.uptimeNanoseconds - startedAt.uptimeNanoseconds
                let seconds = limit / 1_000_000_000 + (limit % 1_000_000_000 == 0 ? 0 : 1)
                throw ExecutionError.scriptTimedOut(seconds: Int(max(1, seconds)))
            }

            let delay = pollingDelayMilliseconds(now: now, deadline: deadline.uptimeNanoseconds)
            if outputReachedEnd {
                Thread.sleep(forTimeInterval: Double(delay) / 1_000)
            } else {
                var descriptor = pollfd(
                    fd: readFileDescriptor,
                    events: Int16(POLLIN | POLLHUP | POLLERR),
                    revents: 0
                )
                let pollResult = Darwin.poll(&descriptor, 1, delay)
                if pollResult == -1, errno != EINTR {
                    let errorCode = errno
                    terminateProcessGroup(rootPID: processID)
                    reapProcess(processID)
                    throw ExecutionError.processIOFailed(errorCode)
                }
            }
        }

        let output = collector.data
        let exitStatus = decodedExitStatus(status)
        guard exitStatus == 0 else {
            // The byte limit can split a multibyte character at the end.
            var message = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if collector.wasTruncated {
                message += L10n.tr("\n（输出已截断）")
            }
            throw ExecutionError.scriptFailed(message.isEmpty ? L10n.tr("退出状态 %@", String(exitStatus)) : message)
        }
    }

    private static func spawnScriptProcess(
        executable: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: URL,
        outputFileDescriptor: Int32
    ) throws -> pid_t {
        var fileActions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        try checkPOSIX(posix_spawn_file_actions_init(&fileActions))
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        try checkPOSIX(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }

        let standardInputResult = "/dev/null".withCString { path in
            posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, path, O_RDONLY, 0)
        }
        try checkPOSIX(standardInputResult)
        try checkPOSIX(posix_spawn_file_actions_adddup2(&fileActions, outputFileDescriptor, STDOUT_FILENO))
        try checkPOSIX(posix_spawn_file_actions_adddup2(&fileActions, outputFileDescriptor, STDERR_FILENO))
        try checkPOSIX(posix_spawn_file_actions_addclose(&fileActions, outputFileDescriptor))
        let changeDirectoryResult = workingDirectory.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return EINVAL }
            if #available(macOS 26.0, *) {
                return posix_spawn_file_actions_addchdir(&fileActions, path)
            } else {
                return posix_spawn_file_actions_addchdir_np(&fileActions, path)
            }
        }
        try checkPOSIX(changeDirectoryResult)

        var defaultSignals = sigset_t()
        sigemptyset(&defaultSignals)
        sigaddset(&defaultSignals, SIGPIPE)
        try checkPOSIX(posix_spawnattr_setsigdefault(&attributes, &defaultSignals))
        var signalMask = sigset_t()
        sigemptyset(&signalMask)
        try checkPOSIX(posix_spawnattr_setsigmask(&attributes, &signalMask))
        let flags = POSIX_SPAWN_SETSID
            | POSIX_SPAWN_CLOEXEC_DEFAULT
            | POSIX_SPAWN_SETSIGDEF
            | POSIX_SPAWN_SETSIGMASK
        try checkPOSIX(posix_spawnattr_setflags(&attributes, Int16(flags)))

        let processArguments = [executable] + arguments
        let environmentEntries = environment.map { "\($0.key)=\($0.value)" }
        var processID: pid_t = 0
        let result = try executable.withCString { executablePath in
            try withCStringArray(processArguments) { argumentPointers in
                try withCStringArray(environmentEntries) { environmentPointers in
                    posix_spawn(
                        &processID,
                        executablePath,
                        &fileActions,
                        &attributes,
                        argumentPointers,
                        environmentPointers
                    )
                }
            }
        }
        try checkPOSIX(result)
        return processID
    }

    private static func configurePipeDescriptor(_ descriptor: Int32, nonBlocking: Bool) throws {
        let descriptorFlags = fcntl(descriptor, F_GETFD)
        guard descriptorFlags != -1,
              fcntl(descriptor, F_SETFD, descriptorFlags | FD_CLOEXEC) != -1 else {
            throw ExecutionError.processIOFailed(errno)
        }
        guard nonBlocking else { return }
        let statusFlags = fcntl(descriptor, F_GETFL)
        guard statusFlags != -1,
              fcntl(descriptor, F_SETFL, statusFlags | O_NONBLOCK) != -1 else {
            throw ExecutionError.processIOFailed(errno)
        }
    }

    private static func makeOutputPipe() throws -> (read: FileHandle, write: FileHandle) {
        let pipe = Pipe()
        do {
            let readHandle = try moveAboveStandardDescriptors(pipe.fileHandleForReading)
            let writeHandle = try moveAboveStandardDescriptors(pipe.fileHandleForWriting)
            return (readHandle, writeHandle)
        } catch {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            throw error
        }
    }

    private static func moveAboveStandardDescriptors(_ handle: FileHandle) throws -> FileHandle {
        let descriptor = handle.fileDescriptor
        guard descriptor <= STDERR_FILENO else { return handle }
        let duplicate = fcntl(descriptor, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
        guard duplicate > STDERR_FILENO else {
            throw ExecutionError.processIOFailed(errno)
        }
        do {
            try handle.close()
        } catch {
            _ = Darwin.close(duplicate)
            throw error
        }
        return FileHandle(fileDescriptor: duplicate, closeOnDealloc: true)
    }

    private static func drainAvailableOutput(
        from descriptor: Int32,
        into collector: BoundedOutputCollector
    ) throws -> Bool {
        var buffer = [UInt8](repeating: 0, count: 8 * 1_024)
        for _ in 0..<32 {
            let bytesRead = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if bytesRead > 0 {
                collector.append(Data(buffer.prefix(bytesRead)))
                continue
            }
            if bytesRead == 0 { return true }
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { return false }
            throw ExecutionError.processIOFailed(errno)
        }
        return false
    }

    private static func pollingDelayMilliseconds(now: UInt64, deadline: UInt64) -> Int32 {
        let remainingNanoseconds = deadline > now ? deadline - now : 0
        let roundedMilliseconds = remainingNanoseconds / 1_000_000
            + (remainingNanoseconds % 1_000_000 == 0 ? 0 : 1)
        return Int32(max(1, min(50, roundedMilliseconds)))
    }

    private static func reapProcess(_ processID: pid_t) {
        var status: Int32 = 0
        while waitpid(processID, &status, 0) == -1, errno == EINTR {}
    }

    private static func withCStringArray<Result>(
        _ strings: [String],
        operation: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws -> Result
    ) throws -> Result {
        guard strings.allSatisfy({ !$0.contains("\0") }) else {
            throw ExecutionError.processLaunchFailed(EINVAL)
        }
        var pointers: [UnsafeMutablePointer<CChar>?] = []
        defer { pointers.forEach { free($0) } }
        for string in strings {
            guard let pointer = strdup(string) else {
                throw ExecutionError.processLaunchFailed(ENOMEM)
            }
            pointers.append(pointer)
        }
        pointers.append(nil)
        return try pointers.withUnsafeMutableBufferPointer { buffer in
            try operation(buffer.baseAddress!)
        }
    }

    private static func checkPOSIX(_ result: Int32) throws {
        guard result == 0 else {
            throw ExecutionError.processLaunchFailed(result)
        }
    }

    private static func decodedExitStatus(_ status: Int32) -> Int32 {
        let terminatingSignal = status & 0x7f
        return terminatingSignal == 0 ? (status >> 8) & 0xff : 128 + terminatingSignal
    }

    private static func shellArguments(_ script: String?, urls: [URL]) -> [String] {
        ["-lc", script ?? "", "rightclickassistant"] + urls.map(\.path)
    }

    private static func appleScriptArguments(_ script: String?, urls: [URL]) -> [String] {
        ["-e", script ?? "", "--"] + urls.map(\.path)
    }

    private static func terminateProcessGroup(rootPID: pid_t) {
        guard rootPID > 0 else { return }
        _ = killpg(rootPID, SIGSTOP)
        _ = killpg(rootPID, SIGKILL)
    }

    private static func workingDirectory(for url: URL?) throws -> URL {
        guard let url else { throw ExecutionError.noSelection }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ExecutionError.missingTarget
        }
        return try validatedDirectory(isDirectory.boolValue ? url : url.deletingLastPathComponent())
    }

    private static func validatedDirectory(_ url: URL) throws -> URL {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ExecutionError.missingTarget
        }
        return resolved
    }

    private static func availableURL(for fileName: String, in directory: URL, manager: FileManager) -> URL {
        let original = directory.appendingPathComponent(fileName)
        guard pathIsOccupied(original, manager: manager) else { return original }
        let source = URL(fileURLWithPath: fileName)
        let ext = source.pathExtension
        let stem = source.deletingPathExtension().lastPathComponent
        var index = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !pathIsOccupied(candidate, manager: manager) { return candidate }
            index += 1
        }
    }

    private static func pathIsOccupied(_ url: URL, manager: FileManager) -> Bool {
        manager.fileExists(atPath: url.path) || (try? manager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    enum ExecutionError: LocalizedError, Equatable {
        case missingTarget
        case noSelection
        case nothingToPaste
        case missingCutItem(String)
        case pasteInProgress
        case emptyScript
        case scriptFailed(String)
        case scriptTimedOut(seconds: Int)
        case invalidRequest
        case actionDisabled
        case conditionsNotMet
        case invalidFileName
        case openFailed
        case openTimedOut
        case processLaunchFailed(Int32)
        case processWaitFailed(Int32)
        case processIOFailed(Int32)
        case pasteboardWriteFailed

        var errorDescription: String? {
            switch self {
            case .missingTarget: L10n.tr("目标应用或目录不存在，请重新编辑此动作。")
            case .noSelection: L10n.tr("没有可处理的文件或目录。")
            case .nothingToPaste: L10n.tr("还没有剪切任何项目。")
            case .missingCutItem(let name): L10n.tr("找不到已剪切的项目“%@”。请检查文件位置或重新连接磁盘后再试。", name)
            case .pasteInProgress: L10n.tr("上一次粘贴仍在进行，请完成后再试。")
            case .emptyScript: L10n.tr("脚本内容为空。")
            case let .scriptFailed(message): L10n.tr("脚本执行失败：%@", String(describing: message))
            case let .scriptTimedOut(seconds): L10n.tr("脚本执行超过 %@ 秒，已停止脚本进程组。", String(describing: seconds))
            case .invalidRequest: L10n.tr("执行请求无效。")
            case .actionDisabled: L10n.tr("该动作已被停用。")
            case .conditionsNotMet: L10n.tr("当前文件或目录不符合动作执行条件。")
            case .invalidFileName: L10n.tr("模板文件名无效。")
            case .openFailed: L10n.tr("系统无法打开目标，请确认目标仍然可用。")
            case .openTimedOut: L10n.tr("系统打开目标超时，请稍后重试。")
            case let .processLaunchFailed(code): L10n.tr("脚本进程启动失败（错误码 %@）。", String(describing: code))
            case let .processWaitFailed(code): L10n.tr("等待脚本进程失败（错误码 %@）。", String(describing: code))
            case let .processIOFailed(code): L10n.tr("读取脚本输出失败（错误码 %@）。", String(describing: code))
            case .pasteboardWriteFailed: L10n.tr("无法写入系统剪贴板。")
            }
        }
    }

    private final class BoundedOutputCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let limit: Int
        private var buffer = Data()
        private var truncated = false

        init(limit: Int) {
            self.limit = limit
        }

        func append(_ data: Data) {
            lock.lock()
            defer { lock.unlock() }
            let remaining = max(0, limit - buffer.count)
            if remaining > 0 { buffer.append(data.prefix(remaining)) }
            if data.count > remaining { truncated = true }
        }

        var data: Data {
            lock.lock()
            defer { lock.unlock() }
            return buffer
        }

        var wasTruncated: Bool {
            lock.lock()
            defer { lock.unlock() }
            return truncated
        }
    }

    private final class ErrorBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Error?

        func set(_ error: Error?) {
            lock.lock()
            value = error
            lock.unlock()
        }

        func get() -> Error? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }
}
