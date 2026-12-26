import AppKit
import Darwin
import Foundation

private final class LockedTestResults: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []

    func append(_ value: String) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(value)
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

@main
@MainActor
struct ActionStoreSmoke {
    static func main() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("RightClickAssistantExecutor-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }

        let suiteName = "com.local.RightClickAssistant.executor-tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("无法创建执行器测试偏好域")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try testRequestValidation(in: root)
        try testShellQuotedPaths()
        try testPreparedExecution(in: root, defaults: defaults)
        try testSameDirectoryPaste(in: root, defaults: defaults)
        try testPartialPaste(in: root, defaults: defaults)
        try testTemplatePathConfinement(in: root, defaults: defaults)
        try testMissingTargetFails(in: root, defaults: defaults)
        try testScriptStandardInputIsEOF(in: root, defaults: defaults)
        testScriptOutputIsBounded(in: root, defaults: defaults)
        testTruncatedUTF8Output(in: root, defaults: defaults)
        testInfiniteOutputCannotBypassTimeout(in: root, defaults: defaults)
        testScriptTimeoutTerminatesChildren(in: root, defaults: defaults)
        try testConfiguredScriptTimeout(in: root, defaults: defaults)
        testSortingPersistence(defaults: defaults)
        testExecutionSession()
        testCutBatchCoordination(defaults: defaults)
        try testConcurrentTemplateCreation(in: root)
        try testDanglingTemplateName(in: root)
        try testImportPersistence(defaults: defaults)
        try testNewerConfigurationProtection()
        testMultipleStores()
        try testApplicationTitles(in: root, defaults: defaults)
        try await testExecutionFeedback(in: root, defaults: defaults)

        print("宿主执行器测试通过")
    }

    private static func testMultipleStores() {
        let suite = "com.local.RightClickAssistant.multiple-stores.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = ActionStore(defaults: defaults)
        let second = ActionStore(defaults: UserDefaults(suiteName: suite)!)
        let action = first.actions[0]
        precondition(action.isEnabled && action.isFavorite)
        first.setEnabled(false, for: action)
        second.setFavorite(false, for: action)
        precondition(!second.actions[0].isEnabled, "收藏不能撤销另一实例刚保存的启用状态")
        precondition(first.assign(actionID: action.id, toGroup: "open"))
        second.refreshConfigurationIfNeeded()
        let saved = SharedPreferences.configuration(defaults: defaults)
        precondition(saved == first.configuration && saved == second.configuration)
        precondition(!saved.actions[0].isFavorite && !saved.actions[0].isEnabled && saved.actions[0].groupID == "open")
        var draft = action
        draft.title = "新名称"
        precondition(!second.upsert(draft, replacing: action), "旧草稿不能覆盖修改过的动作")
        draft = saved.actions[0]
        draft.title = "新名称"
        precondition(second.upsert(draft, replacing: saved.actions[0]))
        precondition(!first.remove(action), "不能根据旧名称的确认框删除他人刚修改的动作")
        precondition(first.remove(draft))
        second.setEnabled(true, for: action)
        precondition(!second.upsert(draft, replacing: draft))
        precondition(!second.actions.contains { $0.id == action.id }, "旧窗口不能恢复已删除的动作")
        let group = first.groups[0]
        var edited = group
        edited.title = "文档"
        precondition(first.saveGroup(edited, replacing: group))
        precondition(!second.removeGroup(group))
        precondition(!second.saveGroup(group, replacing: group))
        precondition(first.removeGroup(edited))
        precondition(!second.saveGroup(group, replacing: edited))
        precondition(!second.upsert(second.actions[0], replacing: saved.actions[1]))
        precondition(second.configuration == first.configuration)
    }

    private static func testApplicationTitles(in root: URL, defaults: UserDefaults) throws {
        let app = root.appendingPathComponent("Editor.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "com.example.RCATest",
            "CFBundleDisplayName": "My Editor",
            "CFBundleName": "Example",
            "CFBundlePackageType": "APPL"
        ], format: .xml, options: 0)
        try info.write(to: contents.appendingPathComponent("Info.plist"))
        let store = ActionStore(defaults: defaults)
        for kind: ActionKind in [.application, .terminal] {
            var action = store.action(fromApplicationURL: app, kind: kind)
            precondition(action.displayTitle(language: .english) == (kind == .terminal ? "Open in My Editor" : "Open with My Editor"))
            action.title = kind == .terminal ? "在 我的工具 打开" : "使用 我的工具 打开"
            precondition(action.displayTitle(language: .english) == action.title)
        }
    }

    private static func testShellQuotedPaths() throws {
        let paths = ["/tmp/空 格/'quoted' $(printf BAD) `printf BAD` $HOME.txt", "/tmp/line\nbreak\\file.txt"]
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let arguments = urls.map { PathCopyFormat.shellQuoted.text(for: [$0]) }.joined(separator: " ")
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", "printf '%s\\0' " + arguments]
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0)
        let actual = output.fileHandleForReading.readDataToEndOfFile()
        let expected = Data((paths.joined(separator: "\0") + "\0").utf8)
        precondition(actual == expected, "引号路径必须能作为单个 Shell 参数且不触发变量或命令展开")
    }

    private static func testExecutionSession() {
        var session = ExecutionSession()
        let first = session.begin(terminateAfterExecution: true)
        let second = session.begin(terminateAfterExecution: false)
        precondition(!session.finish(first), "首个任务完成不能终止其他任务")
        precondition(!session.finish(UUID()), "未知任务不能触发退出")
        precondition(session.finish(second))
        precondition(!session.finish(second), "重复完成不能重复退出")

        var queued = ExecutionSession()
        let copy = queued.begin(terminateAfterExecution: true)
        precondition(queued.finish(copy) && queued.pendingExitID == copy)
        let terminal = queued.begin(terminateAfterExecution: false)
        precondition(queued.pendingExitID == nil, "连续右键动作必须取消上一个动作的待退出请求")
        precondition(queued.finish(terminal) && queued.pendingExitID == terminal)
        queued.keepRunning()
        precondition(queued.pendingExitID == nil, "用户手动打开窗口必须取消待退出请求")

        var reversed = ExecutionSession()
        let slow = reversed.begin(terminateAfterExecution: true)
        let fast = reversed.begin(terminateAfterExecution: false)
        precondition(!reversed.finish(fast))
        precondition(reversed.finish(slow))

        var foreground = ExecutionSession()
        let running = foreground.begin(terminateAfterExecution: true)
        foreground.keepRunning()
        precondition(!foreground.finish(running), "用户打开主窗口后应保留应用")
        let next = foreground.begin(terminateAfterExecution: false)
        precondition(!foreground.finish(next))
    }

    private static func testCutBatchCoordination(defaults: UserDefaults) {
        let clipboard = CutClipboard()
        clipboard.replace(paths: ["/old-a", "/old-b"], defaults: defaults)
        let old = clipboard.snapshot(defaults: defaults)
        clipboard.replace(paths: ["/new"], defaults: defaults)
        clipboard.complete(old, remaining: ["/old-b"], defaults: defaults)
        precondition(clipboard.snapshot(defaults: defaults).paths == ["/new"])

        // Even cutting the exact same paths again creates a new batch.
        let previous = clipboard.snapshot(defaults: defaults)
        clipboard.replace(paths: previous.paths, defaults: defaults)
        clipboard.complete(previous, remaining: [], defaults: defaults)
        precondition(clipboard.snapshot(defaults: defaults).paths == previous.paths)
        let current = clipboard.snapshot(defaults: defaults)
        clipboard.complete(current, remaining: ["/failed"], defaults: defaults)
        precondition(clipboard.snapshot(defaults: defaults).paths == ["/failed"])

        precondition(clipboard.beginPaste())
        let result = LockedTestResults()
        DispatchQueue.global().sync {
            if clipboard.beginPaste() {
                result.append("重复粘贴进入临界区")
                clipboard.endPaste()
            }
        }
        clipboard.endPaste()
        precondition(result.values.isEmpty)
        precondition(clipboard.beginPaste())
        clipboard.endPaste()
    }

    private static func testConcurrentTemplateCreation(in root: URL) throws {
        let directory = root.appendingPathComponent("concurrent-templates", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("existing".utf8).write(to: directory.appendingPathComponent("文稿.txt"))
        let errors = LockedTestResults()
        DispatchQueue.concurrentPerform(iterations: 64) { index in
            let action = ConfiguredAction(
                kind: .template, title: "新建文稿", templateExtension: "txt", templateContent: "payload-\(index)"
            )
            do {
                try HostActionExecutor.execute(action: action, urls: [directory], revealCreatedFiles: false)
            } catch { errors.append(error.localizedDescription) }
        }
        precondition(errors.values.isEmpty, "并发新建失败：\(errors.values)")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        precondition(files.count == 65, "并发新建丢失文件")
        let contents = try Set(files.map { try String(contentsOf: $0, encoding: .utf8) })
        precondition(contents == Set(["existing"] + (0..<64).map { "payload-\($0)" }), "文件内容被覆盖")
    }

    private static func testDanglingTemplateName(in root: URL) throws {
        let directory = root.appendingPathComponent("dangling-template", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let link = directory.appendingPathComponent("文稿.txt")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "missing.txt")
        let action = ConfiguredAction(kind: .template, title: "新建文稿", templateExtension: "txt", templateContent: "new")
        try HostActionExecutor.execute(action: action, urls: [directory], revealCreatedFiles: false)
        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        precondition(destination == "missing.txt")
        let contents = try String(contentsOf: directory.appendingPathComponent("文稿 2.txt"), encoding: .utf8)
        precondition(contents == "new")
    }

    private static func testImportPersistence(defaults: UserDefaults) throws {
        let store = ActionStore(defaults: defaults)
        let imported = AssistantConfiguration(actions: [ConfiguredAction(kind: .shell, title: "导入脚本", script: "echo imported")], groups: [])
        store.importConfiguration(try ConfigurationTransfer.decode(ConfigurationTransfer.encode(imported)))
        precondition(store.configuration == imported)
        precondition(ActionStore(defaults: defaults).configuration == imported)
    }

    private static func testNewerConfigurationProtection() throws {
        let suite = "com.local.RightClickAssistant.version-tests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = AssistantConfiguration.defaultValue
        let future = Data(#"{"version":99,"actions":[{"kind":"unknown"}],"groups":[]}"#.utf8)
        SharedPreferences.saveConfiguration(original, defaults: defaults)
        let openStore = ActionStore(defaults: defaults)
        defaults.set(future, forKey: SharedPreferences.configurationKey)
        openStore.setEnabled(false, for: original.actions[0])
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) == future)
        precondition(openStore.configuration == original && openStore.isConfigurationReadOnly)

        let reopened = ActionStore(defaults: defaults)
        reopened.removeGroup(original.groups[0])
        precondition(reopened.isConfigurationReadOnly && reopened.configuration == original)
        let originalData = try reopened.exportConfigurationData(original: true)
        let compatibleBackup = try ConfigurationTransfer.decode(reopened.exportConfigurationData())
        precondition(originalData == future && compatibleBackup == original)
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) == future)
        defaults.removeObject(forKey: SharedPreferences.configurationKey)
        defaults.set(future, forKey: SharedPreferences.lastKnownGoodConfigurationKey)
        let backupOnly = ActionStore(defaults: defaults)
        precondition(backupOnly.isConfigurationReadOnly && backupOnly.actions.isEmpty)
        let exported = try backupOnly.exportConfigurationData(original: true)
        precondition(exported == future && !backupOnly.hasCompatibleConfiguration)
        precondition((try? backupOnly.exportConfigurationData()) == nil, "不能把应急空列表导出为备份")
        precondition(defaults.object(forKey: SharedPreferences.configurationKey) == nil)
        precondition(defaults.data(forKey: SharedPreferences.lastKnownGoodConfigurationKey) == future)
        backupOnly.importConfiguration(original)
        precondition(!backupOnly.isConfigurationReadOnly && backupOnly.configuration == original)
        precondition(defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) == future)
        precondition(ActionStore(defaults: defaults).configuration == original)
    }

    private static func testExecutionFeedback(in root: URL, defaults: UserDefaults) async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let store = ActionStore(defaults: defaults)
        let slow = ConfiguredAction(kind: .shell, title: "慢动作", script: "/bin/sleep 0.3")
        let fast = ConfiguredAction(kind: .shell, title: "快动作", script: ":")
        store.importConfiguration(AssistantConfiguration(actions: [slow, fast], groups: []))
        for action in [slow, fast] {
            let url = SharedPreferences.executionURL(actionID: action.id, urls: [root], isContainer: true, defaults: defaults)!
            store.handleExecutionURL(url, terminateAfterExecution: false)
        }
        precondition(store.runningExecutionCount == 2)
        precondition(store.executions.allSatisfy { $0.finishedAt == nil })
        let deadline = Date().addingTimeInterval(10)
        while store.runningExecutionCount > 0 && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(store.runningExecutionCount == 0, "执行状态未结束")
        precondition(store.executions.count == 2)
        precondition(store.executions.allSatisfy { $0.outcome == .succeeded && $0.finishedAt != nil })
        precondition(store.executions[0].finishedAt! >= store.executions[1].finishedAt!)

        let cut = ConfiguredAction(kind: .builtIn, title: "剪切", builtInOperation: .cut)
        store.upsert(cut)
        let request = SharedPreferences.executionURL(actionID: cut.id, urls: [root], isContainer: false, defaults: defaults)!
        store.handleExecutionURL(request, terminateAfterExecution: false)
        while store.runningExecutionCount > 0 && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(store.runningExecutionCount == 0)
        precondition(defaults.stringArray(forKey: SharedPreferences.cutPathsKey) == [root.standardizedFileURL.path],
                     "后台剪切必须使用当前存储实例的偏好域")
    }

    private static func testSortingPersistence(defaults: UserDefaults) {
        let firstGroup = ActionGroup(id: "group-first", title: "第一组")
        let secondGroup = ActionGroup(id: "group-second", title: "第二组")
        let thirdGroup = ActionGroup(id: "group-third", title: "第三组")
        let firstAction = ConfiguredAction(
            id: "action-first",
            kind: .shell,
            title: "第一项",
            groupID: firstGroup.id,
            script: "true"
        )
        let secondAction = ConfiguredAction(
            id: "action-second",
            kind: .shell,
            title: "第二项",
            groupID: secondGroup.id,
            script: "true"
        )
        let thirdAction = ConfiguredAction(
            id: "action-third",
            kind: .shell,
            title: "第三项",
            groupID: thirdGroup.id,
            script: "true"
        )
        precondition(SharedPreferences.saveConfiguration(
            AssistantConfiguration(
                actions: [firstAction, secondAction, thirdAction],
                groups: [firstGroup, secondGroup, thirdGroup]
            ),
            defaults: defaults
        ))

        let store = ActionStore(defaults: defaults)
        store.move(actionID: firstAction.id, to: thirdAction.id)
        precondition(store.actions.last == firstAction, "应能拖到最后")
        store.move(actionID: firstAction.id, to: secondAction.id)
        store.move(actionID: thirdAction.id, to: firstAction.id)
        store.moveGroup(thirdGroup, by: -1)
        store.moveGroup(groupID: secondGroup.id, to: firstGroup.id)
        store.moveGroup(groupID: secondGroup.id, to: firstGroup.id)
        precondition(store.groups[1] == secondGroup, "向后拖动一格应生效")
        store.moveGroup(groupID: secondGroup.id, to: firstGroup.id)

        let expectedActionIDs = [thirdAction.id, firstAction.id, secondAction.id]
        let expectedGroupIDs = [secondGroup.id, firstGroup.id, thirdGroup.id]
        precondition(store.actions.map(\.id) == expectedActionIDs)
        precondition(store.groups.map(\.id) == expectedGroupIDs)

        let persisted = SharedPreferences.configuration(defaults: defaults)
        precondition(persisted.actions.map(\.id) == expectedActionIDs)
        precondition(persisted.groups.map(\.id) == expectedGroupIDs)

        let reloaded = ActionStore(defaults: defaults)
        precondition(reloaded.actions.map(\.id) == expectedActionIDs)
        precondition(reloaded.groups.map(\.id) == expectedGroupIDs)
        precondition(reloaded.actions(in: .group(secondGroup.id), matching: "  Shell ") == [secondAction])
        precondition(reloaded.actions(in: .all, matching: "第三组") == [thirdAction])
        reloaded.setFavorite(true, for: firstAction)
        reloaded.setEnabled(false, for: firstAction)
        precondition(reloaded.actions(in: .disabled, matching: "").map(\.id) == [firstAction.id])
        precondition(reloaded.actions(in: .enabled, matching: "第一项").isEmpty)
        precondition(reloaded.actions(in: .favorites, matching: "").map(\.id) == [firstAction.id])
        let draft = reloaded.duplicateDraft(for: reloaded.actions[1])
        precondition(draft.id != firstAction.id && !draft.isFavorite && !draft.isEnabled)
        precondition(draft.script == firstAction.script && draft.groupID == firstGroup.id)
        precondition(!reloaded.assign(actionID: firstAction.id, toGroup: "missing"))
        precondition(reloaded.assign(actionID: firstAction.id, toGroup: secondGroup.id))
        precondition(reloaded.actions(in: .group(secondGroup.id), matching: "").count == 2)
        precondition(reloaded.assign(actionID: firstAction.id, toGroup: nil))
        let saved = ActionStore(defaults: defaults)
        precondition(saved.actions.count == 3 && saved.actions(in: .group(nil), matching: "").first?.id == firstAction.id)
        var template = TemplatePreset.markdown.makeAction()
        template.conditions = ActionConditions(fileExtensions: ["png"])
        saved.upsert(template)
        precondition(saved.actions(in: .all, matching: ".MD") == [template])
        precondition(saved.actions(in: .enabled, matching: ".png") == [template])
        let copy = ConfiguredAction(kind: .builtIn, title: "Copy", builtInOperation: .copyPath, pathCopyFormat: .shellQuoted)
        saved.upsert(copy)
        precondition(saved.actions(in: .all, matching: PathCopyFormat.shellQuoted.title) == [copy])
    }

    private static func testPreparedExecution(in root: URL, defaults: UserDefaults) throws {
        let disabled = ConfiguredAction(
            id: "disabled-request",
            kind: .shell,
            title: "已停用请求",
            isEnabled: false,
            script: "echo disabled"
        )
        precondition(SharedPreferences.saveConfiguration(
            AssistantConfiguration(actions: [disabled], groups: []),
            defaults: defaults
        ))
        let disabledURL = SharedPreferences.executionURL(
            actionID: disabled.id,
            urls: [root],
            isContainer: false,
            defaults: defaults
        )!
        expectFailure(.actionDisabled) {
            _ = try HostActionExecutor.prepareExecution(from: disabledURL, defaults: defaults)
        }

        let valid = ConfiguredAction(
            id: "valid-request",
            kind: .shell,
            title: "有效请求",
            conditions: ActionConditions(
                allowsFiles: false,
                allowsFolders: false,
                allowsContainer: true
            ),
            script: #"touch "$1/prepared-execution""#
        )
        precondition(SharedPreferences.saveConfiguration(
            AssistantConfiguration(actions: [valid], groups: []),
            defaults: defaults
        ))
        let validURL = SharedPreferences.executionURL(
            actionID: valid.id,
            urls: [root],
            isContainer: true,
            defaults: defaults
        )!
        let prepared = try HostActionExecutor.prepareExecution(from: validURL, defaults: defaults)
        try HostActionExecutor.execute(action: prepared.action, urls: prepared.urls, defaults: defaults)
        precondition(FileManager.default.fileExists(atPath: root.appendingPathComponent("prepared-execution").path))
        expectFailure(.invalidRequest) {
            _ = try HostActionExecutor.prepareExecution(from: validURL, defaults: defaults)
        }
    }

    private static func testRequestValidation(in root: URL) throws {
        let file = root.appendingPathComponent("request.txt")
        try Data().write(to: file)

        let disabled = ConfiguredAction(
            kind: .shell,
            title: "已停用",
            isEnabled: false,
            script: "echo disabled"
        )
        expectFailure(.actionDisabled) {
            try HostActionExecutor.validateRequest(action: disabled, urls: [file], isContainer: false)
        }

        let containerOnly = ConfiguredAction(
            kind: .shell,
            title: "仅空白处",
            conditions: ActionConditions(
                allowsFiles: false,
                allowsFolders: false,
                allowsContainer: true
            ),
            script: "echo container"
        )
        try HostActionExecutor.validateRequest(action: containerOnly, urls: [root], isContainer: true)
        expectFailure(.conditionsNotMet) {
            try HostActionExecutor.validateRequest(action: containerOnly, urls: [file], isContainer: false)
        }
    }

    private static func testSameDirectoryPaste(in root: URL, defaults: UserDefaults) throws {
        let source = root.appendingPathComponent("same-directory.txt")
        try Data("keep-name".utf8).write(to: source)
        defaults.set([source.path], forKey: SharedPreferences.cutPathsKey)

        let paste = ConfiguredAction(
            kind: .builtIn,
            title: "粘贴",
            builtInOperation: .paste
        )
        try HostActionExecutor.execute(action: paste, urls: [root], defaults: defaults)

        precondition(FileManager.default.fileExists(atPath: source.path))
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("same-directory 2.txt").path))
        precondition(defaults.stringArray(forKey: SharedPreferences.cutPathsKey)?.isEmpty == true)
    }

    private static func testPartialPaste(in root: URL, defaults: UserDefaults) throws {
        let folder = root.appendingPathComponent("paste-target", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("available.txt")
        let missing = root.appendingPathComponent("missing.txt")
        try Data("kept".utf8).write(to: source)
        defaults.set([missing.path, source.path], forKey: SharedPreferences.cutPathsKey)
        let paste = ConfiguredAction(kind: .builtIn, title: "粘贴", builtInOperation: .paste)
        expectFailure(.missingCutItem("missing.txt")) {
            try HostActionExecutor.execute(action: paste, urls: [folder], defaults: defaults)
        }
        precondition(FileManager.default.fileExists(atPath: folder.appendingPathComponent("available.txt").path))
        precondition(defaults.stringArray(forKey: SharedPreferences.cutPathsKey) == [missing.path])
        try Data().write(to: missing)
        try HostActionExecutor.execute(action: paste, urls: [folder], defaults: defaults)
        precondition(FileManager.default.fileExists(atPath: folder.appendingPathComponent("missing.txt").path))
        precondition(defaults.stringArray(forKey: SharedPreferences.cutPathsKey)?.isEmpty == true)
    }

    private static func testTemplatePathConfinement(in root: URL, defaults: UserDefaults) throws {
        let targetDirectory = root.appendingPathComponent("template-target", isDirectory: true)
        try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
        let outside = root.appendingPathComponent("outside.txt")
        let template = ConfiguredAction(
            kind: .template,
            title: "新建../outside",
            conditions: ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true),
            templateExtension: "txt",
            templateContent: "safe"
        )

        try HostActionExecutor.execute(
            action: template,
            urls: [targetDirectory],
            defaults: defaults,
            revealCreatedFiles: false
        )

        precondition(!FileManager.default.fileExists(atPath: outside.path))
        let created = try FileManager.default.contentsOfDirectory(at: targetDirectory, includingPropertiesForKeys: nil)
        precondition(created.count == 1)
        precondition(created[0].deletingLastPathComponent().standardizedFileURL == targetDirectory.standardizedFileURL)
    }

    private static func testMissingTargetFails(in root: URL, defaults: UserDefaults) throws {
        let missing = root.appendingPathComponent("missing", isDirectory: true)
        let template = ConfiguredAction(
            kind: .template,
            title: "新建文件",
            templateExtension: "txt"
        )
        expectFailure(.missingTarget) {
            try HostActionExecutor.execute(
                action: template,
                urls: [missing],
                defaults: defaults,
                revealCreatedFiles: false
            )
        }
    }

    private static func testScriptOutputIsBounded(in root: URL, defaults: UserDefaults) {
        let script = ConfiguredAction(
            kind: .shell,
            title: "大输出",
            script: "yes x | head -c 100000; exit 7"
        )
        do {
            try HostActionExecutor.execute(action: script, urls: [root], defaults: defaults)
            preconditionFailure("大输出失败脚本不应成功")
        } catch let HostActionExecutor.ExecutionError.scriptFailed(message) {
            precondition(message.utf8.count <= 65_600)
            // The marker follows the interface language, which depends on the machine.
            let marker = L10n.tr("\n（输出已截断）").trimmingCharacters(in: .whitespacesAndNewlines)
            precondition(message.contains(marker), "截断输出缺少提示")
        } catch {
            preconditionFailure("大输出脚本返回了错误类型：\(error)")
        }
    }

    private static func testTruncatedUTF8Output(in root: URL, defaults: UserDefaults) {
        // At 65,535 bytes the collector has room for just one byte of the last character.
        let script = ConfiguredAction(
            kind: .shell, title: "中文错误",
            script: "printf '错误'; /usr/bin/printf '%65529s' x; printf '中'; exit 7"
        )
        do {
            try HostActionExecutor.execute(action: script, urls: [root], defaults: defaults)
            preconditionFailure("失败脚本不应成功")
        } catch let HostActionExecutor.ExecutionError.scriptFailed(message) {
            precondition(message.hasPrefix("错误") && message.hasSuffix(L10n.tr("\n（输出已截断）")))
        } catch {
            preconditionFailure("返回了无关错误：\(error)")
        }
    }

    private static func testScriptStandardInputIsEOF(in root: URL, defaults: UserDefaults) throws {
        let script = ConfiguredAction(
            kind: .shell,
            title: "标准输入为空",
            script: "cat >/dev/null"
        )
        try HostActionExecutor.execute(
            action: script,
            urls: [root],
            defaults: defaults,
            scriptTimeout: .seconds(1)
        )
    }

    private static func testScriptTimeoutTerminatesChildren(in root: URL, defaults: UserDefaults) {
        let directPIDFile = root.appendingPathComponent("timeout-direct.pid")
        let detachedPIDFile = root.appendingPathComponent("timeout-detached.pid")
        let readyFile = root.appendingPathComponent("timeout-ready")
        let script = ConfiguredAction(
            kind: .shell,
            title: "超时进程组",
            script: #"""
            sleep 30 >/dev/null 2>&1 &
            direct=$!
            printf '%s\n' "$direct" > "$1/timeout-direct.pid"

            /bin/sh -c '
              sleep 30 >/dev/null 2>&1 &
              printf "%s\n" "$!" > "$1/timeout-detached.pid"
            ' timeout-helper "$1"

            printf 'ready\n' > "$1/timeout-ready"
            wait "$direct"
            """#
        )
        expectFailure(.scriptTimedOut(seconds: 1)) {
            try HostActionExecutor.execute(
                action: script,
                urls: [root],
                defaults: defaults,
                scriptTimeout: .seconds(1)
            )
        }

        precondition(FileManager.default.fileExists(atPath: readyFile.path), "超时发生在测试进程布置完成之前")
        let directPID = readPID(directPIDFile)
        let detachedPID = readPID(detachedPIDFile)
        precondition(directPID != detachedPID)
        let survivors = processesStillAlive([directPID, detachedPID])
        precondition(survivors.isEmpty, "超时后仍有进程存活：\(survivors.sorted())")
    }

    private static func testInfiniteOutputCannotBypassTimeout(in root: URL, defaults: UserDefaults) {
        let script = ConfiguredAction(
            kind: .shell,
            title: "无限输出超时",
            script: "yes"
        )
        let startedAt = ProcessInfo.processInfo.systemUptime
        expectFailure(.scriptTimedOut(seconds: 1)) {
            try HostActionExecutor.execute(
                action: script,
                urls: [root],
                defaults: defaults,
                scriptTimeout: .milliseconds(100)
            )
        }
        precondition(
            ProcessInfo.processInfo.systemUptime - startedAt < 2,
            "持续输出绕过了脚本超时"
        )
    }

    private static func testConfiguredScriptTimeout(in root: URL, defaults: UserDefaults) throws {
        precondition(ConfiguredAction(kind: .shell, title: "默认").effectiveScriptTimeout == 30)
        precondition(ConfiguredAction(kind: .shell, title: "过小", scriptTimeout: 0).effectiveScriptTimeout == 1)
        precondition(ConfiguredAction(kind: .shell, title: "过大", scriptTimeout: 99_999).effectiveScriptTimeout == 3_600)

        let script = ConfiguredAction(kind: .shell, title: "动作超时", script: "/bin/sleep 5", scriptTimeout: 1)
        let restored = try JSONDecoder().decode(ConfiguredAction.self, from: JSONEncoder().encode(script))
        precondition(restored.scriptTimeout == 1, "脚本超时必须随配置保存")
        let legacy = try JSONDecoder().decode(
            ConfiguredAction.self,
            from: Data(#"{"kind":"shell","title":"旧配置","script":"true"}"#.utf8)
        )
        precondition(legacy.scriptTimeout == nil && legacy.effectiveScriptTimeout == 30, "旧配置应使用默认超时")

        let startedAt = ProcessInfo.processInfo.systemUptime
        expectFailure(.scriptTimedOut(seconds: 1)) {
            try HostActionExecutor.execute(action: script, urls: [root], defaults: defaults)
        }
        precondition(ProcessInfo.processInfo.systemUptime - startedAt < 4, "未使用动作配置的超时")
        precondition(
            HostActionExecutor.ExecutionError.scriptTimedOut(seconds: 45).errorDescription?.contains("45") == true,
            "超时提示应显示实际秒数"
        )
    }

    private static func readPID(_ file: URL) -> pid_t {
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let processID = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              processID > 1 else {
            preconditionFailure("无效 PID 文件：\(file.lastPathComponent)")
        }
        return processID
    }

    private static func processesStillAlive(
        _ processIDs: Set<pid_t>,
        timeout: TimeInterval = 3
    ) -> Set<pid_t> {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var remaining = processIDs

        repeat {
            remaining = Set(remaining.filter { processID in
                while true {
                    errno = 0
                    if kill(processID, 0) == 0 { return true }
                    if errno == ESRCH { return false }
                    if errno == EINTR { continue }
                    return true
                }
            })
            if remaining.isEmpty {
                return []
            }
            Thread.sleep(forTimeInterval: 0.02)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return remaining
    }

    private static func expectFailure(
        _ expectedError: HostActionExecutor.ExecutionError,
        operation: () throws -> Void
    ) {
        do {
            try operation()
            preconditionFailure("预期操作失败，但实际成功")
        } catch let error as HostActionExecutor.ExecutionError {
            precondition(error == expectedError, "错误类型不符：\(error)")
        } catch {
            preconditionFailure("返回了无关错误：\(error)")
        }
    }
}
