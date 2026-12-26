import Foundation

private final class CountingFileManager: FileManager, @unchecked Sendable {
    private(set) var queryCount = 0

    override func fileExists(atPath path: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool {
        queryCount += 1
        return super.fileExists(atPath: path, isDirectory: isDirectory)
    }
}

@main
struct SharedPreferencesSmoke {
    static func main() throws {
        let suiteName = "com.local.RightClickAssistant.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            fatalError("无法创建测试偏好域")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        testDefaults(defaults)
        try testLegacyMigration(defaults)
        try testLegacyMigrationEdgeCases(defaults)
        testConditions()
        testConfigurationRoundTrip(defaults)
        try testV2GroupIconMigration(defaults)
        try testConfigurationRecovery(defaults)
        try testForwardCompatibleDecode()
        try testPathCopyFormats()
        testExecutionURL(defaults)
        try testConfigurationTransfer()
        try testConfigurationCache(defaults)
        try testSharedMatchContext()

        print("V3 共享配置测试通过")
    }

    private static func testConfigurationTransfer() throws {
        let original = AssistantConfiguration.defaultValue
        let restored = try ConfigurationTransfer.decode(ConfigurationTransfer.encode(original))
        precondition(restored == original.normalized())
        let empty = AssistantConfiguration(actions: [], groups: [])
        let emptyRestored = try ConfigurationTransfer.decode(ConfigurationTransfer.encode(empty))
        precondition(emptyRestored == empty)

        var future = original
        future.version = AssistantConfiguration.currentVersion + 1
        var duplicate = original
        duplicate.actions.append(duplicate.actions[0])
        var orphan = original
        orphan.actions[0].groupID = "missing-group"
        var blank = original
        blank.actions[0].title = "  "
        var malformedBuiltIn = original
        malformedBuiltIn.actions[0].builtInOperation = nil
        let invalidData = try [future, duplicate, orphan, blank, malformedBuiltIn].map { try JSONEncoder().encode($0) }
            + [Data("{}".utf8), Data("not-json".utf8)]
        for data in invalidData {
            do {
                _ = try ConfigurationTransfer.decode(data)
                preconditionFailure("无效导入必须被拒绝")
            } catch {}
        }
        var older = original
        older.version = 2
        let upgraded = try ConfigurationTransfer.decode(JSONEncoder().encode(older))
        precondition(upgraded == older.normalized())
        let v1 = try ConfigurationTransfer.decode(Data(#"{"version":1,"actions":[]}"#.utf8))
        precondition(v1 == empty)
        do {
            _ = try ConfigurationTransfer.decode(Data(#"{"version":99,"actions":[{"kind":"futureAction"}]}"#.utf8))
            preconditionFailure("新版配置应在解析动作前报告版本问题")
        } catch ConfigurationTransfer.TransferError.unsupportedVersion(99) {}

        let invalidActions = [
            ConfiguredAction(kind: .application, title: "缺少应用"),
            ConfiguredAction(kind: .terminal, title: "相对路径", targetPath: "./app"),
            ConfiguredAction(kind: .directory, title: "目录", targetPath: ""),
            ConfiguredAction(kind: .template, title: "文件", templateExtension: ""),
            ConfiguredAction(kind: .template, title: "文件", templateNamePattern: "../{{date}}"),
            ConfiguredAction(kind: .shell, title: "空脚本", script: "\n\t "),
            ConfiguredAction(kind: .appleScript, title: "非法字符", script: "return\0"),
            ConfiguredAction(kind: .shell, title: "数量冲突", conditions: ActionConditions(
                minimumSelectionCount: 3, maximumSelectionCount: 2), script: "true"),
            ConfiguredAction(kind: .shell, title: "无效目录", conditions: ActionConditions(pathPrefixes: ["relative"]), script: "true"),
            ConfiguredAction(kind: .shell, title: "无显示位置", conditions: ActionConditions(
                allowsFiles: false, allowsFolders: false, allowsContainer: false), script: "true")
        ]
        for action in invalidActions {
            let data = try ConfigurationTransfer.encode(AssistantConfiguration(actions: [action], groups: []))
            do {
                _ = try ConfigurationTransfer.decode(data)
                preconditionFailure("导入接受了无效动作 \(action.title)")
            } catch let ConfigurationTransfer.TransferError.invalidAction(name, reason) {
                precondition(name == action.title && reason == action.validationMessage)
            }
        }
        let offline = AssistantConfiguration(actions: [
            ConfiguredAction(kind: .directory, title: "移动硬盘", targetPath: "/Volumes/Offline/Notes"),
            ConfiguredAction(kind: .application, title: "按标识查找", bundleIdentifier: "com.example.Editor")
        ], groups: [])
        let restoredOffline = try ConfigurationTransfer.decode(ConfigurationTransfer.encode(offline))
        precondition(restoredOffline == offline, "临时离线的目录和应用不能阻止导入")
    }

    private static func testConfigurationCache(_ defaults: UserDefaults) throws {
        let cache = SharedConfigurationCache(defaults: defaults)
        var configuration = AssistantConfiguration.defaultValue
        precondition(SharedPreferences.saveConfiguration(configuration, defaults: defaults))
        precondition(cache.configuration() == configuration)
        precondition(cache.configuration() == configuration)
        configuration.actions[0].isEnabled.toggle()
        precondition(SharedPreferences.saveConfiguration(configuration, defaults: defaults))
        precondition(cache.configuration() == configuration, "缓存必须读取配置变更")
        defaults.set(Data("corrupt".utf8), forKey: SharedPreferences.configurationKey)
        precondition(cache.configuration() == configuration, "损坏配置仍应恢复备份")
        defaults.removeObject(forKey: SharedPreferences.configurationKey)
        precondition(cache.configuration() == configuration)
        let empty = AssistantConfiguration(actions: [], groups: [])
        precondition(SharedPreferences.saveConfiguration(empty, defaults: defaults))
        precondition(cache.configuration() == empty, "导入空配置后不能显示旧动作")
    }

    private static func testSharedMatchContext() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("readme.MD")
        try Data().write(to: file)
        let manager = CountingFileManager()
        let context = ActionMatchContext(urls: [file, directory], isContainer: false, fileManager: manager)
        let unrestricted = ActionConditions()
        let scoped = ActionConditions(fileExtensions: ["md"], pathPrefixes: [directory.path])
        for _ in 0..<100 {
            precondition(unrestricted.matches(context: context))
            precondition(scoped.matches(context: context))
        }
        precondition(manager.queryCount == 2, "各动作应复用文件元数据")
        precondition(!ActionConditions(allowsFolders: false).matches(context: context))
        precondition(!ActionConditions(maximumSelectionCount: 1).matches(context: context))

        let container = ActionMatchContext(urls: [directory], isContainer: true, fileManager: manager)
        precondition(scoped.matches(context: container))
        precondition(manager.queryCount == 2, "空白处条件无需查询文件类型")
        precondition(!ActionConditions(allowsContainer: false).matches(context: container))
        precondition(!ActionConditions().matches(context: ActionMatchContext(urls: [], isContainer: false)))

        let alias = directory.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: directory)
        let aliased = ActionMatchContext(urls: [alias.appendingPathComponent("readme.MD")], isContainer: false)
        precondition(scoped.matches(context: aliased), "符号链接仍应匹配真实路径")
        let sibling = ActionMatchContext(urls: [URL(fileURLWithPath: directory.path + "-other/readme.MD")], isContainer: false)
        precondition(!scoped.matches(context: sibling), "路径前缀必须匹配目录边界")
    }

    private static func testDefaults(_ defaults: UserDefaults) {
        let configuration = SharedPreferences.configuration(defaults: defaults)
        precondition(configuration.version == AssistantConfiguration.currentVersion)
        precondition(configuration.actions.contains { $0.builtInOperation == .copyPath })
        precondition(configuration.actions.contains { $0.kind == .template })
        precondition(configuration.actions.contains { $0.kind == .terminal })
    }

    private static func testLegacyMigration(_ defaults: UserDefaults) throws {
        clearConfigurationState(defaults)
        defaults.set(
            ["openInTerminal", "copyName", "copyPath", "newTextFile"],
            forKey: "orderedActionIDs"
        )
        defaults.set(["copyName", "newTextFile"], forKey: "enabledActionIDs")
        let legacyApplication = LegacyApplication(
            id: "legacy-editor",
            applicationName: "Editor",
            bundleIdentifier: "com.example.Editor",
            applicationPath: "/Applications/Editor.app",
            menuTitle: "用 Editor 打开",
            isEnabled: true
        )
        defaults.set(try JSONEncoder().encode([legacyApplication]), forKey: "applicationActions")

        let configuration = SharedPreferences.configuration(defaults: defaults)
        precondition(configuration.actions.first?.id == "terminal.system")
        precondition(configuration.actions.first(where: { $0.id == "builtin.copyPath" })?.isEnabled == false)
        precondition(configuration.actions.first(where: { $0.id == "template.text" })?.isEnabled == true)
        precondition(configuration.actions.contains { $0.id == "legacy-editor" && $0.kind == .application })
    }

    private static func testLegacyMigrationEdgeCases(_ defaults: UserDefaults) throws {
        clearConfigurationState(defaults)
        let applicationOnly = LegacyApplication(
            id: "application-only",
            applicationName: "Application Only",
            bundleIdentifier: "com.example.ApplicationOnly",
            applicationPath: "/Applications/Application Only.app",
            menuTitle: "用 Application Only 打开",
            isEnabled: true
        )
        defaults.set(try JSONEncoder().encode([applicationOnly]), forKey: "applicationActions")

        let migratedApplicationOnly = SharedPreferences.configuration(defaults: defaults)
        precondition(migratedApplicationOnly.actions.contains { $0.id == applicationOnly.id })

        clearConfigurationState(defaults)
        defaults.set(["copyPath", "copyName", "newTextFile", "openInTerminal"], forKey: "orderedActionIDs")
        let missingEnabledIDs = SharedPreferences.configuration(defaults: defaults)
        precondition(missingEnabledIDs.actions.allSatisfy(\.isEnabled))

        clearConfigurationState(defaults)
        defaults.set(["copyPath", "copyName", "newTextFile", "openInTerminal"], forKey: "orderedActionIDs")
        defaults.set([String](), forKey: "enabledActionIDs")
        let explicitlyDisabled = SharedPreferences.configuration(defaults: defaults)
        precondition(explicitlyDisabled.actions.allSatisfy { !$0.isEnabled })
    }

    private static func testConditions() {
        let markdown = URL(fileURLWithPath: "/tmp/right-click-test/readme.MD")
        let swift = URL(fileURLWithPath: "/tmp/right-click-test/main.swift")
        let conditions = ActionConditions(
            allowsFiles: true,
            allowsFolders: false,
            allowsContainer: false,
            fileExtensions: [".md", "MD"],
            minimumSelectionCount: 1,
            maximumSelectionCount: 2,
            pathPrefixes: ["/tmp/right-click-test"]
        )
        precondition(conditions.fileExtensions == ["md"])
        precondition(conditions.matches(urls: [markdown], isContainer: false))
        precondition(!conditions.matches(urls: [swift], isContainer: false))
        precondition(!conditions.matches(urls: [markdown, markdown, markdown], isContainer: false))
        precondition(!conditions.matches(urls: [URL(fileURLWithPath: "/other/readme.md")], isContainer: false))

        let rootScoped = ActionConditions(pathPrefixes: ["/"])
        precondition(rootScoped.matches(urls: [markdown], isContainer: false))
        precondition(rootScoped.matches(urls: [URL(fileURLWithPath: "/Users/test/file.txt")], isContainer: false))

        let container = ActionConditions(allowsFiles: false, allowsFolders: false, allowsContainer: true)
        precondition(container.matches(urls: [URL(fileURLWithPath: "/tmp", isDirectory: true)], isContainer: true))
    }

    private static func testConfigurationRoundTrip(_ defaults: UserDefaults) {
        let group = ActionGroup(id: "group", title: "测试")
        let action = ConfiguredAction(
            id: "action",
            kind: .shell,
            title: "运行测试",
            isFavorite: true,
            groupID: group.id,
            script: "echo ok"
        )
        let configuration = AssistantConfiguration(
            actions: [action, action],
            groups: [group, group],
            showsFavoritesAtTopLevel: false
        )
        defaults.set(SharedPreferences.encoded(configuration), forKey: SharedPreferences.configurationKey)

        let restored = SharedPreferences.configuration(defaults: defaults)
        precondition(restored.actions == [action])
        precondition(restored.groups == [group])
        precondition(!restored.showsFavoritesAtTopLevel)
    }

    private static func testV2GroupIconMigration(_ defaults: UserDefaults) throws {
        let legacyFiles = ActionGroup(id: "files", title: "文件", symbolName: "doc.on.doc")
        let customGroup = ActionGroup(id: "custom", title: "自定义", symbolName: "doc.on.doc")
        let migrated = AssistantConfiguration(
            version: 2,
            actions: [],
            groups: [legacyFiles, customGroup]
        ).normalized()

        precondition(migrated.version == AssistantConfiguration.currentVersion)
        precondition(migrated.groups.first(where: { $0.id == "files" })?.symbolName == "folder.fill")
        precondition(migrated.groups.first(where: { $0.id == "custom" })?.symbolName == "doc.on.doc")

        let customizedFiles = AssistantConfiguration(
            version: 2,
            actions: [],
            groups: [ActionGroup(id: "files", title: "文件", symbolName: "star.fill")]
        ).normalized()
        precondition(customizedFiles.groups.first?.symbolName == "star.fill")

        let currentVersionChoice = AssistantConfiguration(
            version: AssistantConfiguration.currentVersion,
            actions: [],
            groups: [legacyFiles]
        ).normalized()
        precondition(currentVersionChoice.groups.first?.symbolName == "doc.on.doc")

        clearConfigurationState(defaults)
        let legacyData = try JSONEncoder().encode(
            AssistantConfiguration(
                version: 2,
                actions: [],
                groups: [legacyFiles]
            )
        )
        defaults.set(legacyData, forKey: SharedPreferences.configurationKey)
        let loaded = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(loaded.configuration.version == AssistantConfiguration.currentVersion)
        let persistedData = defaults.data(forKey: SharedPreferences.configurationKey)!
        let persisted = try JSONDecoder().decode(AssistantConfiguration.self, from: persistedData)
        precondition(persisted.version == AssistantConfiguration.currentVersion)
        precondition(persisted.groups.first?.symbolName == "folder.fill")
    }

    private static func testConfigurationRecovery(_ defaults: UserDefaults) throws {
        clearConfigurationState(defaults)
        let orphanedBackup = AssistantConfiguration(
            actions: [ConfiguredAction(id: "backup-only", kind: .shell, title: "仅备份", script: "echo backup")],
            groups: []
        )
        let orphanedBackupData = try JSONEncoder().encode(orphanedBackup)
        defaults.set(orphanedBackupData, forKey: SharedPreferences.lastKnownGoodConfigurationKey)
        let restoredMissingPrimary = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(restoredMissingPrimary.issue == nil)
        precondition(restoredMissingPrimary.recoveredFromLastKnownGood)
        precondition(restoredMissingPrimary.configuration == orphanedBackup.normalized())
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) != nil)

        clearConfigurationState(defaults)
        let unrecoverableData = Data("not-json-without-backup".utf8)
        defaults.set(unrecoverableData, forKey: SharedPreferences.configurationKey)
        let safeFailure = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(safeFailure.issue == .corruptedData)
        precondition(!safeFailure.recoveredFromLastKnownGood)
        precondition(safeFailure.configuration.actions.isEmpty)
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) == unrecoverableData)
        precondition(defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) == unrecoverableData)

        clearConfigurationState(defaults)
        let goodConfiguration = AssistantConfiguration(
            actions: [ConfiguredAction(id: "known-good", kind: .shell, title: "已验证", script: "echo ok")],
            groups: []
        )
        let goodData = try JSONEncoder().encode(goodConfiguration)
        defaults.set(goodData, forKey: SharedPreferences.configurationKey)

        let initialLoad = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(initialLoad.issue == nil)
        precondition(!initialLoad.recoveredFromLastKnownGood)

        for incomplete in [#"{}"#, #"{"version":3,"groups":[]}"#, #"{"version":3,"actions":[]}"#] {
            let data = Data(incomplete.utf8)
            defaults.set(data, forKey: SharedPreferences.configurationKey)
            let result = SharedPreferences.loadConfiguration(defaults: defaults)
            precondition(result.issue == .corruptedData && result.recoveredFromLastKnownGood)
            precondition(result.configuration == goodConfiguration, "残缺配置不能清空有效备份")
            precondition(defaults.data(forKey: SharedPreferences.configurationKey) == data)
        }

        let corruptedData = Data("not-json".utf8)
        defaults.set(corruptedData, forKey: SharedPreferences.configurationKey)
        let recoveredCorruption = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(recoveredCorruption.issue == .corruptedData)
        precondition(recoveredCorruption.recoveredFromLastKnownGood)
        precondition(recoveredCorruption.configuration == goodConfiguration.normalized())
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) == corruptedData)
        precondition(defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) == corruptedData)
        precondition(defaults.string(forKey: SharedPreferences.configurationLoadIssueKey) == "corruptedData")

        defaults.set(SharedPreferences.encoded(recoveredCorruption.configuration), forKey: SharedPreferences.configurationKey)
        precondition(defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) == corruptedData)

        let futureVersion = AssistantConfiguration.currentVersion + 1
        let futureData = Data(
            #"{"version":\#(futureVersion),"actions":[{"kind":"futureAction","title":"未来动作"}],"groups":[]}"#.utf8
        )
        defaults.set(futureData, forKey: SharedPreferences.configurationKey)
        let recoveredFuture = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(recoveredFuture.issue == .unsupportedVersion(futureVersion))
        precondition(recoveredFuture.recoveredFromLastKnownGood)
        precondition(recoveredFuture.configuration == goodConfiguration.normalized())
        precondition(defaults.data(forKey: SharedPreferences.configurationKey) == futureData)
        precondition(defaults.data(forKey: SharedPreferences.configurationRecoveryDataKey) == futureData)
        precondition(defaults.data(forKey: SharedPreferences.previousConfigurationRecoveryDataKey) == corruptedData)

        clearConfigurationState(defaults)
        defaults.set("not data", forKey: SharedPreferences.configurationKey)
        let wrongType = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(wrongType.issue == .corruptedData && wrongType.configuration.actions.isEmpty)
        precondition(defaults.string(forKey: SharedPreferences.configurationKey) == "not data")
        clearConfigurationState(defaults)
        defaults.set(corruptedData, forKey: SharedPreferences.lastKnownGoodConfigurationKey)
        let badBackup = SharedPreferences.loadConfiguration(defaults: defaults)
        precondition(badBackup.issue == .corruptedData && badBackup.configuration.actions.isEmpty)
        precondition(defaults.data(forKey: SharedPreferences.lastKnownGoodConfigurationKey) == corruptedData)
        clearConfigurationState(defaults)
    }

    private static func testForwardCompatibleDecode() throws {
        let data = Data(#"{"kind":"shell","title":"最小脚本","script":"echo ok"}"#.utf8)
        let action = try JSONDecoder().decode(ConfiguredAction.self, from: data)
        precondition(action.isEnabled)
        precondition(!action.isFavorite)
        precondition(action.symbolName == ActionKind.shell.symbolName)
        precondition(action.conditions.allowsContainer)
    }

    private static func testPathCopyFormats() throws {
        let legacy = Data(#"{"kind":"builtIn","title":"复制路径","builtInOperation":"copyPath"}"#.utf8)
        let restored = try JSONDecoder().decode(ConfiguredAction.self, from: legacy)
        precondition(restored.pathCopyFormat == .absolute, "旧配置必须保持完整路径复制")
        for format in PathCopyFormat.allCases {
            var action = restored
            action.pathCopyFormat = format
            let decoded = try JSONDecoder().decode(ConfiguredAction.self, from: JSONEncoder().encode(action))
            precondition(decoded == action, "路径格式必须随配置保存和导出")
            precondition(format.text(for: []).isEmpty)
        }

        let urls = [URL(fileURLWithPath: "/work/项目 one/a.txt"), URL(fileURLWithPath: "/work/项目 two/b.md")]
        precondition(PathCopyFormat.absolute.text(for: urls) == "/work/项目 one/a.txt\n/work/项目 two/b.md")
        precondition(PathCopyFormat.relative.text(for: urls) == "项目 one/a.txt\n项目 two/b.md")
        precondition(PathCopyFormat.relative.text(for: [urls[0]]) == "a.txt")
        let sameFolder = [urls[0], URL(fileURLWithPath: "/work/项目 one/c.txt")]
        precondition(PathCopyFormat.relative.text(for: sameFolder) == "a.txt\nc.txt")
        let similarPrefixes = [URL(fileURLWithPath: "/a/b/item"), URL(fileURLWithPath: "/a/bc/item")]
        precondition(PathCopyFormat.relative.text(for: similarPrefixes) == "b/item\nbc/item")
        precondition(PathCopyFormat.relative.text(for: [URL(fileURLWithPath: "/")]) == ".")

        let encodedURL = URL(fileURLWithPath: "/work/空 格#%.txt")
        let fileLink = PathCopyFormat.fileURL.text(for: [encodedURL])
        precondition(fileLink.hasPrefix("file:///work/"))
        precondition(fileLink.contains("%20") && fileLink.contains("%23") && fileLink.contains("%25"))
        precondition(URL(string: fileLink)?.path == encodedURL.path)
        let markdownURL = URL(fileURLWithPath: "/work/a[b](c)*.txt")
        precondition(PathCopyFormat.markdown.text(for: [markdownURL]) == "[a\\[b\\]\\(c\\)\\*\\.txt](<\(markdownURL.absoluteString)>)")
        let hidden = [".gitignore", "archive.tar.gz", "README", "文件.md"].map { URL(fileURLWithPath: "/work/" + $0) }
        precondition(PathCopyFormat.filenameWithoutExtension.text(for: hidden) == ".gitignore\narchive.tar\nREADME\n文件")
    }

    private static func testExecutionURL(_ defaults: UserDefaults) {
        let targets = [
            URL(fileURLWithPath: "/tmp/空 格/文件.md"),
            URL(fileURLWithPath: "/tmp/a&b.txt")
        ]
        let createdAt = Date(timeIntervalSince1970: 10_000)
        precondition(SharedPreferences.executionURL(
            actionID: "script.test", urls: targets, isContainer: true, defaults: defaults
        ) == nil, "空白处请求只能对应一个目录")
        let url = SharedPreferences.executionURL(
            actionID: "script.test",
            urls: targets,
            isContainer: false,
            defaults: defaults,
            createdAt: createdAt
        )!
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        precondition(components.queryItems?.map(\.name) == ["request"])
        precondition(!url.absoluteString.contains("script.test"))
        precondition(!url.absoluteString.contains("target"))

        let restored = SharedPreferences.executionRequest(
            from: url,
            defaults: defaults,
            now: createdAt.addingTimeInterval(1)
        )!
        precondition(restored.actionID == "script.test")
        precondition(restored.urls.map(\.path) == targets.map(\.path))
        precondition(!restored.isContainer)
        precondition(SharedPreferences.executionRequest(from: url, defaults: defaults, now: createdAt) == nil)

        let legacyURL = URL(string: "rightclickassistant://execute?action=template.text&target=/tmp")!
        precondition(SharedPreferences.executionRequest(from: legacyURL, defaults: defaults, now: createdAt) == nil)

        let expiredURL = SharedPreferences.executionURL(
            actionID: "script.expired",
            urls: targets,
            isContainer: false,
            defaults: defaults,
            createdAt: createdAt.addingTimeInterval(-60)
        )!
        precondition(SharedPreferences.executionRequest(from: expiredURL, defaults: defaults, now: createdAt) == nil)
    }

    private static func clearConfigurationState(_ defaults: UserDefaults) {
        [
            SharedPreferences.configurationKey,
            SharedPreferences.lastKnownGoodConfigurationKey,
            SharedPreferences.configurationRecoveryDataKey,
            SharedPreferences.previousConfigurationRecoveryDataKey,
            SharedPreferences.configurationLoadIssueKey,
            "enabledActionIDs",
            "orderedActionIDs",
            "applicationActions"
        ].forEach { defaults.removeObject(forKey: $0) }
    }

    private struct LegacyApplication: Codable {
        let id: String
        let applicationName: String
        let bundleIdentifier: String?
        let applicationPath: String
        let menuTitle: String
        let isEnabled: Bool
    }
}
