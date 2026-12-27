import SwiftUI
import UniformTypeIdentifiers

private struct ActionEditorContext: Identifiable {
    let action: ConfiguredAction
    let isNew: Bool
    var id: String { action.id }
}

struct ContentView: View {
    @ObservedObject private var language = LanguageStore.shared
    @EnvironmentObject private var store: ActionStore
    @Environment(\.openSettings) private var openSettings
    @Environment(\.appearsActive) private var appearsActive
    @ObservedObject private var appearance = SkinStore.shared
    private var skin: AssistantSkin { appearance.selection }
    @State private var editingAction: ActionEditorContext?
    @State private var groupEditor: GroupEditorContext?
    @State private var groupPendingDeletion: ActionGroup?
    @State private var isShowingGroupDeleteConfirmation = false
    @State private var searchText = ""
    @State private var filter = ActionFilter.all
    @FocusState private var searchFocused: Bool
    @State private var showsExecutionHistory = false
    @State private var transferError: String?
    @State private var showsUpdate = false
    @State private var showsSetupGuide = false
    @State private var showsMenuPreview = false
    @AppStorage("hasSeenSetupGuideV1") private var hasSeenSetupGuide = false
    @StateObject private var updater = UpdateManager()

    var body: some View {
        let actions = store.actions(in: filter, matching: searchText)
        HStack(spacing: 24) {
            ActionSidebar(
                filter: $filter,
                skin: $appearance.selection,
                onAddGroup: { groupEditor = GroupEditorContext(group: ActionGroup(title: L10n.tr("新分组")), isNew: true) },
                onEditGroup: { groupEditor = GroupEditorContext(group: $0, isNew: false) },
                onDeleteGroup: {
                    groupPendingDeletion = $0
                    isShowingGroupDeleteConfirmation = true
                },
                onPreview: { showsMenuPreview = true }
            )
            VStack(spacing: 0) {
                header(count: actions.count)
                if let issue = store.configurationLoadIssue {
                    configurationWarning(issue, recoveredFromBackup: store.recoveredConfigurationFromLastKnownGood)
                }
                if !store.executions.isEmpty {
                    executionStatus
                }
                actionList(actions)
                footer
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 24)
        .padding(.vertical, 12)
        .background { AssistantBackdrop() }
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: store.groups.map(\.id)) { _, ids in
            if case .group(let id?) = filter, !ids.contains(id) { filter = .all }
        }
        .sheet(isPresented: $showsUpdate) { UpdateView(updater: updater) }
        .sheet(isPresented: $showsSetupGuide, onDismiss: { hasSeenSetupGuide = true }) {
            SetupGuideView()
        }
        .sheet(isPresented: $showsMenuPreview) {
            MenuPreviewView(configuration: store.configuration)
        }
        .onAppear { presentSetupGuideIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshConfigurationIfNeeded()
            presentSetupGuideIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            presentSetupGuideIfNeeded()
        }
        .sheet(item: $editingAction) { context in
            ActionEditor(action: context.action, groups: store.groups) { saved in
                guard store.upsert(saved, replacing: context.isNew ? nil : context.action) else { return false }
                if context.isNew {
                    if !filter.includes(saved) { filter = .all }
                    searchText = ""
                }
                return true
            }
        }
        .sheet(item: $groupEditor) { context in
            GroupEditor(group: context.group, isNew: context.isNew) { group in
                store.saveGroup(group, replacing: context.isNew ? nil : context.group)
            }
        }
        .confirmationDialog(
            L10n.tr("删除分组“%@”？", String(describing: groupPendingDeletion?.localizedTitle ?? "")),
            isPresented: $isShowingGroupDeleteConfirmation
        ) {
            Button(L10n.tr("删除分组"), role: .destructive) {
                guard let group = groupPendingDeletion else { return }
                if !store.removeGroup(group) {
                    transferError = L10n.tr("配置已更改，未执行删除。请核对最新内容后重试。")
                }
                groupPendingDeletion = nil
            }
            Button(L10n.tr("取消"), role: .cancel) { groupPendingDeletion = nil }
        } message: {
            Text(L10n.tr("分组内的动作会保留，并移到未分组。"))
        }
        .alert(L10n.tr("配置操作失败"), isPresented: Binding(
            get: { transferError != nil },
            set: { if !$0 { transferError = nil } }
        )) {
            Button(L10n.tr("好"), role: .cancel) { transferError = nil }
        } message: {
            Text(transferError ?? "")
        }
        .environment(\.assistantSkin, skin)
    }

    private func header(count: Int) -> some View {
        VStack(spacing: skin == .moonlight ? 14 : 18) {
            HStack(spacing: 12) {
                Text(filter.title(in: store.groups))
                    .font(skin == .moonlight ? .system(size: 23, weight: .semibold) : .system(size: 26, weight: .bold))
                    .lineLimit(1)
                Text(String(count))
                    .font(.title3.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
                Menu {
                    if store.isConfigurationReadOnly {
                        Button(L10n.tr("导出新版原始配置…"), systemImage: "square.and.arrow.up") {
                            exportConfiguration(original: true)
                        }
                    }
                    if store.hasCompatibleConfiguration {
                        Button(
                            store.configurationLoadIssue == nil ? L10n.tr("导出配置…") : L10n.tr("导出兼容备份…"),
                            systemImage: "square.and.arrow.up"
                        ) { exportConfiguration() }
                    }
                    Button(L10n.tr("导入配置…"), systemImage: "square.and.arrow.down") { importConfiguration() }
                } label: {
                    toolbarLabel(L10n.tr("配置备份"), systemImage: "externaldrive")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .assistantGlass(in: Capsule(), interactive: true)
                addActionMenu
                    .disabled(store.isConfigurationReadOnly)
            }
            .assistantGlassGroup()
            HStack(spacing: 18) {
                HStack(spacing: 8) {
                    Button { searchFocused = true } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .keyboardShortcut("f")
                        .accessibilityLabel(L10n.tr("搜索动作"))
                    TextField(L10n.tr("搜索动作、分组或扩展名"), text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onExitCommand {
                            searchText = ""
                            searchFocused = false
                        }
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(L10n.tr("清空搜索"))
                    } else if !searchFocused {
                        Text("⌘F").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: toolbarHeight)
                .assistantGlass(in: Capsule())
                .overlay {
                    if searchFocused {
                        Capsule().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
                    }
                }
                Toggle(L10n.tr("收藏显示在一级菜单"), isOn: Binding(
                    get: { store.configuration.showsFavoritesAtTopLevel },
                    set: { store.setShowsFavoritesAtTopLevel($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.callout.weight(.medium))
                .disabled(store.isConfigurationReadOnly)
                .fixedSize()
                .help(L10n.tr("一级菜单最多显示 %@ 个收藏，其余动作放在“右键助手”子菜单。", String(AssistantConfiguration.maximumTopLevelFavorites)))
            }
        }
        .padding(.top, 17)
        .padding(.bottom, skin == .moonlight ? 14 : 18)
    }

    private var executionStatus: some View {
        DisclosureGroup(isExpanded: $showsExecutionHistory) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(store.executions) { execution in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(execution.summary)
                                Spacer()
                                Text(execution.startedAt, style: .time)
                                    .foregroundStyle(.secondary)
                            }
                            if case .failed(let message) = execution.outcome {
                                Text(message)
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .font(.callout)
                .padding(.top, 8)
            }
            .frame(maxHeight: 180)
        } label: {
            HStack(spacing: 8) {
                if store.runningExecutionCount > 0 {
                    ProgressView().controlSize(.small)
                    Text(L10n.tr("正在执行 %@ 个动作", String(describing: store.runningExecutionCount)))
                } else {
                    Text(store.executions.first?.summary ?? L10n.tr("执行记录"))
                }
                Spacer()
                Text(L10n.tr("本次运行记录")).foregroundStyle(.secondary)
            }
            .font(.callout)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
    }

    private func exportConfiguration(original: Bool = false) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = original ? L10n.tr("右键助手新版原始配置.json") : L10n.tr("右键助手配置.json")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportConfigurationData(original: original).write(to: url, options: .atomic)
        } catch {
            transferError = error.localizedDescription
        }
    }

    private func importConfiguration() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let configuration = try ConfigurationTransfer.decode(Data(contentsOf: url))
            let scripts = configuration.actions.filter { $0.kind == .shell || $0.kind == .appleScript }.count
            store.refreshConfigurationIfNeeded()
            let previous = store.configuration
            let previousIssue = store.configurationLoadIssue
            let alert = NSAlert()
            alert.messageText = store.isConfigurationReadOnly
                ? L10n.tr("导入并覆盖来自新版的配置？") : L10n.tr("导入并替换当前配置？")
            alert.informativeText = L10n.tr("文件：%@\n包含 %@ 个动作、%@ 个分组，其中 %@ 个脚本动作。\n\n将替换当前的 %@ 个动作和 %@ 个分组。需要保留当前配置时，请先取消并导出。导入本身不会执行任何动作。", String(describing: url.lastPathComponent), String(describing: configuration.actions.count), String(describing: configuration.groups.count), String(describing: scripts), String(describing: store.actions.count), String(describing: store.groups.count))
            alert.addButton(withTitle: L10n.tr("导入并替换")).keyEquivalent = ""
            alert.addButton(withTitle: L10n.tr("取消")).keyEquivalent = "\r"
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            store.refreshConfigurationIfNeeded()
            guard previous == store.configuration, previousIssue == store.configurationLoadIssue,
                  store.importConfiguration(configuration) else {
                transferError = L10n.tr("当前配置已更改，请确认最新内容后重新导入。")
                return
            }
        } catch {
            transferError = error.localizedDescription
        }
    }

    private func configurationWarning(
        _ issue: ConfigurationLoadIssue,
        recoveredFromBackup: Bool
    ) -> some View {
        let message: String = switch issue {
        case .corruptedData:
            recoveredFromBackup
                ? L10n.tr("配置数据损坏，已使用最近一次有效配置；原始数据已保留用于恢复。")
                : L10n.tr("配置数据损坏且没有有效备份，已暂停全部动作；原始数据已保留用于恢复。")
        case let .unsupportedVersion(version):
            recoveredFromBackup
                ? L10n.tr("配置来自新版（v%@），当前只读显示最近的兼容备份。可分别导出原始配置和兼容备份。", String(version))
                : L10n.tr("配置来自新版（v%@），没有兼容备份。已暂停动作和编辑，可导出原始配置或升级应用。", String(version))
        }
        return Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
            .background(.orange.opacity(0.08))
    }

    private var addActionMenu: some View {
        Menu {
            Menu(L10n.tr("基础动作")) {
                Button(L10n.tr("复制路径")) { editBuiltIn(.copyPath) }
                Button(L10n.tr("复制文件名")) { editBuiltIn(.copyName) }
                Button(L10n.tr("剪切")) { editBuiltIn(.cut) }
                Button(L10n.tr("粘贴已剪切项目")) { editBuiltIn(.paste) }
            }
            Divider()
            Button(L10n.tr("应用…"), systemImage: "app") { chooseApplication(kind: .application) }
            Button(L10n.tr("终端…"), systemImage: "apple.terminal") { chooseApplication(kind: .terminal) }
            Button(L10n.tr("常用目录…"), systemImage: "folder") { chooseDirectory() }
            Divider()
            Menu {
                ForEach(TemplatePreset.allCases) { preset in
                    Button("\(preset.title) (.\(preset.fileExtension))") {
                        create(preset.makeAction(groups: store.groups))
                    }
                }
                Divider()
                Button(L10n.tr("自定义文本模板…")) { create(store.draft(for: .template)) }
            } label: {
                Label(L10n.tr("文件模板"), systemImage: "doc.badge.plus")
            }
            Button(L10n.tr("Shell 脚本"), systemImage: "chevron.left.forwardslash.chevron.right") { create(store.draft(for: .shell)) }
            Button("AppleScript", systemImage: "applescript") { create(store.draft(for: .appleScript)) }
        } label: {
            toolbarLabel(L10n.tr("添加动作"), systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(appearsActive ? Color.white : .primary)
        .assistantGlass(in: Capsule(), interactive: true, tint: appearsActive ? addActionTint : nil)
    }

    private var addActionTint: Color {
        skin == .moonlight ? .accentColor : Color(red: 0.02, green: 0.32, blue: 0.88)
    }

    private var toolbarHeight: CGFloat { skin == .moonlight ? 32 : 36 }

    private func toolbarLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
            Text(title)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, skin == .moonlight ? 13 : 15)
        .frame(height: toolbarHeight)
        .contentShape(Capsule())
    }

    private func presentSetupGuideIfNeeded() {
        guard !hasSeenSetupGuide, !showsSetupGuide,
              NSApp.activationPolicy() == .regular,
              let window = NSApp.keyWindow,
              window.isVisible,
              AppLanguage.allCases.map(\.appName).contains(window.title),
              !showsUpdate, !showsMenuPreview, editingAction == nil, groupEditor == nil else { return }
        showsSetupGuide = true
    }

    private var allowsReordering: Bool {
        !store.isConfigurationReadOnly && filter == .all && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func actionList(_ actions: [ConfiguredAction]) -> some View {
        GeometryReader { geometry in
            actionScrollView(actions, compact: geometry.size.height < 444)
        }
    }

    private func actionScrollView(_ actions: [ConfiguredAction], compact: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if actions.isEmpty {
                    ContentUnavailableView {
                        Label(L10n.tr("没有匹配的动作"), systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text(L10n.tr("更换搜索词，或从右上角添加新动作。"))
                    } actions: {
                        if filter != .all || !searchText.isEmpty {
                            Button(L10n.tr("显示全部动作")) {
                                filter = .all
                                searchText = ""
                            }
                        }
                    }
                    .frame(minHeight: 240)
                }
                ForEach(actions) { action in
                    ActionRow(
                        action: action,
                        groupTitle: ActionFilter.group(action.groupID).title(in: store.groups),
                        compact: compact,
                        allowsReordering: allowsReordering,
                        onEdit: { editingAction = ActionEditorContext(action: action, isNew: false) },
                        onDuplicate: { editingAction = ActionEditorContext(action: store.duplicateDraft(for: action), isNew: true) },
                        onDelete: { original in
                            if !store.remove(original) {
                                transferError = L10n.tr("配置已更改，未执行删除。请核对最新内容后重试。")
                            }
                        }
                    )
                    .disabled(store.isConfigurationReadOnly)
                    .overlay(alignment: .bottom) {
                        if action.id != actions.last?.id {
                            Divider().padding(.leading, 87).padding(.trailing, 12)
                        }
                    }
                }
            }
            .padding(5)
            .assistantPanel()
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .id(filter)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Group {
                if store.isConfigurationReadOnly {
                    Label(L10n.tr("配置只读"), systemImage: "lock")
                } else if allowsReordering {
                    Label(L10n.tr("拖动排序或移入分组"), systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                } else {
                    Button(L10n.tr("显示全部动作")) {
                        filter = .all
                        searchText = ""
                    }
                    .buttonStyle(.link)
                }
            }
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .fixedSize()
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                footerCommands.labelStyle(.titleAndIcon)
                footerCommands.labelStyle(.titleOnly)
                footerCommands.labelStyle(.iconOnly)
            }
            .assistantGlass(in: Capsule())
        }
        .font(.callout)
        .frame(height: 48)
        .padding(.top, 12)
    }

    private var footerCommands: some View {
        HStack(spacing: 14) {
            Menu {
                Picker(L10n.tr("语言"), selection: $language.selection) {
                    ForEach(AppLanguage.allCases) { choice in
                        Text(choice.nativeName).tag(choice)
                    }
                }
            } label: {
                Image(systemName: "globe")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 22, height: 30)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.tr("界面语言"))
            .accessibilityLabel(L10n.tr("界面语言"))
            Divider().frame(height: 16)
            Button(L10n.tr("扩展设置…"), systemImage: "gearshape") { openSettings() }
                .help(L10n.tr("扩展设置…"))
            Button(L10n.tr("启用向导"), systemImage: "wand.and.stars") { showsSetupGuide = true }
                .help(L10n.tr("启用向导"))
            Button(L10n.tr("检查更新"), systemImage: "arrow.triangle.2.circlepath") {
                store.keepRunning()
                showsUpdate = true
            }
            .help(L10n.tr("检查更新"))
        }
        .fixedSize()
        .buttonStyle(.plain)
        .fontWeight(.medium)
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    private func create(_ draft: ConfiguredAction) {
        var action = draft
        if case .group(let id) = filter { action.groupID = id }
        editingAction = ActionEditorContext(action: action, isNew: true)
    }

    private func editBuiltIn(_ operation: BuiltInOperation) {
        let values: (symbol: String, conditions: ActionConditions)
        switch operation {
        case .copyPath:
            values = ("point.topleft.down.to.point.bottomright.curvepath", ActionConditions())
        case .copyName:
            values = ("doc.on.doc", ActionConditions())
        case .cut:
            values = ("scissors", ActionConditions(allowsContainer: false))
        case .paste:
            values = (
                "doc.on.clipboard",
                ActionConditions(allowsFiles: false, allowsFolders: true, allowsContainer: true)
            )
        }
        create(ConfiguredAction(
            kind: .builtIn,
            title: operation.defaultTitle,
            symbolName: values.symbol,
            conditions: values.conditions,
            builtInOperation: operation
        ))
    }

    private func chooseApplication(kind: ActionKind) {
        let panel = NSOpenPanel()
        panel.title = kind == .terminal ? L10n.tr("选择终端应用") : L10n.tr("选择打开文件的应用")
        panel.prompt = L10n.tr("选择")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        create(store.action(fromApplicationURL: url, kind: kind))
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("选择常用目录")
        panel.prompt = L10n.tr("选择")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        create(store.action(fromDirectoryURL: url))
    }
}
