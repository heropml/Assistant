import SwiftUI
import UniformTypeIdentifiers

struct ActionEditor: View {
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.assistantSkin) private var skin
    @Environment(\.dismiss) private var dismiss
    let groups: [ActionGroup]
    let onSave: (ConfiguredAction) -> Bool
    @State private var saveConflict = false
    @State private var action: ConfiguredAction
    @State private var extensionText: String
    @State private var lastPattern = RenderedTemplate.defaultPattern
    @State private var previewDate = Date()

    init(action: ConfiguredAction, groups: [ActionGroup], onSave: @escaping (ConfiguredAction) -> Bool) {
        self.groups = groups
        self.onSave = onSave
        _action = State(initialValue: action)
        _extensionText = State(initialValue: action.conditions.fileExtensions.joined(separator: ", "))
    }

    var body: some View {
        let validationMessage = action.validationMessage
        VStack(spacing: 0) {
            Form {
                Section(L10n.tr("菜单")) {
                    TextField(L10n.tr("菜单名称"), text: Binding(get: { action.localizedTitle }, set: { action.title = $0 }))
                    TextField(L10n.tr("SF Symbol 图标"), text: $action.symbolName)
                    Picker(L10n.tr("分组"), selection: $action.groupID) {
                        Text(L10n.tr("不分组")).tag(String?.none)
                        ForEach(groups) { group in
                            Text(group.localizedTitle).tag(Optional(group.id))
                        }
                    }
                    Toggle(L10n.tr("启用动作"), isOn: $action.isEnabled)
                    Toggle(L10n.tr("收藏到一级右键菜单"), isOn: $action.isFavorite)
                }

                typeSpecificSection

                Section(L10n.tr("显示条件")) {
                    HStack {
                        Toggle(L10n.tr("文件"), isOn: $action.conditions.allowsFiles)
                        Toggle(L10n.tr("文件夹"), isOn: $action.conditions.allowsFolders)
                        Toggle(L10n.tr("Finder 空白处"), isOn: $action.conditions.allowsContainer)
                    }
                    TextField(L10n.tr("文件扩展名，例如 md, swift, json；留空表示不限"), text: $extensionText)
                        .disabled(!action.conditions.allowsFiles)
                    Stepper(
                        L10n.tr("最少选择 %@ 项", String(describing: action.conditions.minimumSelectionCount)),
                        value: $action.conditions.minimumSelectionCount,
                        in: 1...99
                    )
                    .disabled(!hasItemContext)
                    Stepper(
                        maximumSelectionLabel,
                        value: Binding(
                            get: { action.conditions.maximumSelectionCount ?? 0 },
                            set: { action.conditions.maximumSelectionCount = $0 == 0 ? nil : $0 }
                        ),
                        in: 0...99
                    )
                    .disabled(!hasItemContext)
                    Text(hasItemContext
                         ? L10n.tr("选择数量和扩展名只用于文件或文件夹；Finder 空白处和工具栏未选择项目时不受这些条件限制。")
                         : L10n.tr("当前动作只显示在 Finder 空白处和工具栏未选择项目时；选择数量与扩展名不适用。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L10n.tr("作用目录")) {
                    if action.conditions.pathPrefixes.isEmpty {
                        Text(L10n.tr("所有目录"))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(action.conditions.pathPrefixes, id: \.self) { path in
                            HStack {
                                Text(path)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button(L10n.tr("移除")) {
                                    action.conditions.pathPrefixes.removeAll { $0 == path }
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                    Button(L10n.tr("添加作用目录…"), systemImage: "folder.badge.plus", action: chooseScopeDirectory)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()
            HStack {
                Text(validationMessage ?? L10n.tr("所选路径在执行时会再次检查。"))
                    .font(.caption)
                    .foregroundStyle(validationMessage == nil ? Color.secondary : Color.red)
                Spacer()
                Button(L10n.tr("取消")) { dismiss() }
                    .assistantButton()
                    .keyboardShortcut(.cancelAction)
                Button(L10n.tr("保存")) { save() }
                    .assistantButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(validationMessage != nil)
            }
            .controlSize(.large)
            .padding(16)
        }
        .frame(width: 650, height: editorHeight)
        .background { AssistantBackdrop(subdued: true) }
        .alert(L10n.tr("配置已更改，草稿尚未保存"), isPresented: $saveConflict) {
            Button(L10n.tr("好"), role: .cancel) {}
        } message: {
            Text(L10n.tr("请复制要保留的内容，然后取消编辑，重新打开最新配置。"))
        }
    }

    @ViewBuilder
    private var typeSpecificSection: some View {
        switch action.kind {
        case .builtIn:
            Section(L10n.tr("基础动作")) {
                LabeledContent(L10n.tr("操作"), value: builtInTitle)
                if action.builtInOperation == .copyPath {
                    Picker(L10n.tr("复制格式"), selection: $action.pathCopyFormat) {
                        ForEach(PathCopyFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    Text(action.pathCopyFormat.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .application, .terminal:
            Section(action.kind.title) {
                LabeledContent(L10n.tr("位置"), value: action.targetPath ?? L10n.tr("未选择"))
                Button(action.installedApplicationURL() == nil ? L10n.tr("重新选择应用…") : L10n.tr("更换应用…")) {
                    chooseTargetApplication()
                }
            }
        case .directory:
            Section(L10n.tr("常用目录")) {
                LabeledContent(L10n.tr("位置"), value: action.targetPath ?? L10n.tr("未选择"))
                Button(targetDirectoryExists ? L10n.tr("更换目录…") : L10n.tr("重新选择目录…")) {
                    chooseTargetDirectory()
                }
            }
        case .template:
            Section(L10n.tr("文件模板")) {
                TextField(L10n.tr("扩展名"), text: Binding(
                    get: { action.templateExtension ?? "" },
                    set: { action.templateExtension = $0 }
                ))
                Toggle(L10n.tr("动态文件名与内容"), isOn: Binding(
                    get: { action.templateNamePattern != nil },
                    set: { enabled in
                        if let pattern = action.templateNamePattern { lastPattern = pattern }
                        action.templateNamePattern = enabled ? lastPattern : nil
                    }
                ))
                if action.templateNamePattern != nil {
                    TextField(L10n.tr("文件名（不含扩展名）"), text: Binding(
                        get: { action.templateNamePattern ?? "" },
                        set: { action.templateNamePattern = $0 }
                    ))
                    Text(L10n.tr("文件名和正文可使用 {{date}} 日期、{{time}} 时间、{{folder}} 所在文件夹名。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text(L10n.tr("模板内容"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: Binding(
                    get: { action.templateContent ?? "" },
                    set: { action.templateContent = $0 }
                ))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 100)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.background.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
                if action.templateNamePattern != nil {
                    templatePreview
                }
            }
        case .shell, .appleScript:
            Section(action.kind.title) {
                Text(action.kind == .shell
                     ? L10n.tr("所选路径会作为 $1、$2… 传入；$RCA_DIRECTORY 是当前目录。")
                     : L10n.tr("所选路径会传给 on run argv。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: Binding(
                    get: { action.script ?? "" },
                    set: { action.script = $0 }
                ))
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 130)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.background.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
                LabeledContent(L10n.tr("超时（秒）")) {
                    HStack(spacing: 6) {
                        TextField("", value: scriptTimeoutBinding, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                        Stepper("", value: scriptTimeoutBinding, in: ConfiguredAction.scriptTimeoutRange, step: 10)
                            .labelsHidden()
                    }
                }
                Text(L10n.tr(
                    "超过时间后会停止脚本及其子进程，范围 %@–%@ 秒。",
                    String(describing: ConfiguredAction.scriptTimeoutRange.lowerBound),
                    String(describing: ConfiguredAction.scriptTimeoutRange.upperBound)
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var templatePreview: some View {
        let folder = L10n.tr("项目文档")
        let preview = RenderedTemplate(action: action, folderName: folder, date: previewDate)
        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr("示例文件夹「%@」", folder))
                .font(.caption)
                .foregroundStyle(.secondary)
            Label(preview.fileName, systemImage: "doc.text")
                .font(.callout.weight(.semibold))
                .foregroundStyle(skin.accent)
                .lineLimit(1)
                .truncationMode(.middle)
            if !preview.content.isEmpty {
                Text(verbatim: String(preview.content.prefix(500)))
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(skin.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }

    private var builtInTitle: String {
        switch action.builtInOperation {
        case .copyPath: L10n.tr("复制路径")
        case .copyName: L10n.tr("复制文件名")
        case .cut: L10n.tr("剪切")
        case .paste: L10n.tr("粘贴")
        case nil: L10n.tr("未知")
        }
    }

    private var maximumSelectionLabel: String {
        action.conditions.maximumSelectionCount.map { L10n.tr("最多选择 %@ 项", String(describing: $0)) } ?? L10n.tr("选择数量不设上限")
    }

    private var scriptTimeoutBinding: Binding<Int> {
        Binding(
            get: { action.effectiveScriptTimeout },
            set: { newValue in
                action.scriptTimeout = newValue
                let clamped = action.effectiveScriptTimeout
                // Keep the default out of saved configurations.
                action.scriptTimeout = clamped == ConfiguredAction.defaultScriptTimeout ? nil : clamped
            }
        )
    }

    private var hasItemContext: Bool {
        action.conditions.allowsFiles || action.conditions.allowsFolders
    }

    private var targetDirectoryExists: Bool {
        guard let targetPath = action.targetPath else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private var editorHeight: CGFloat {
        let preferred: CGFloat = switch action.kind {
        case .shell, .appleScript: 820
        case .template: 760
        default: 650
        }
        // Leave room for the sheet's title bar so Save stays reachable on small
        // or scaled displays; the form scrolls when it is shorter than preferred.
        let available = (NSScreen.main?.visibleFrame.height ?? preferred) - 60
        return max(480, min(preferred, available))
    }

    private func save() {
        action.title = action.title.trimmingCharacters(in: .whitespacesAndNewlines)
        action.symbolName = action.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        if action.symbolName.isEmpty { action.symbolName = action.kind.symbolName }
        action.conditions.fileExtensions = ActionConditions.normalizeExtensions(
            extensionText.components(separatedBy: CharacterSet(charactersIn: ",，;； \n"))
        )
        if onSave(action) { dismiss() } else { saveConflict = true }
    }

    private func chooseScopeDirectory() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("选择动作生效的目录")
        panel.prompt = L10n.tr("添加")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let path = panel.url?.path,
              !action.conditions.pathPrefixes.contains(path) else { return }
        action.conditions.pathPrefixes.append(path)
    }

    private func chooseTargetApplication() {
        let oldTarget = action.targetPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let shouldRefreshTitle = action.title == (action.kind == .terminal ? "在终端打开" : "使用应用打开")
            || oldTarget.map { action.title == ConfiguredAction.applicationTitle(for: $0, kind: action.kind) } == true
        let panel = NSOpenPanel()
        panel.title = action.kind == .terminal ? L10n.tr("选择终端应用") : L10n.tr("选择打开文件的应用")
        panel.prompt = L10n.tr("选择")
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        action.targetPath = url.path
        let bundle = Bundle(url: url)
        action.bundleIdentifier = bundle?.bundleIdentifier
        if shouldRefreshTitle {
            action.title = ConfiguredAction.applicationTitle(for: url, kind: action.kind)
        }
    }

    private func chooseTargetDirectory() {
        let oldTarget = action.targetPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let shouldRefreshTitle = action.title == "打开常用目录"
            || oldTarget.map { action.title == "打开 \($0.lastPathComponent)" } == true
        let panel = NSOpenPanel()
        panel.title = L10n.tr("选择常用目录")
        panel.prompt = L10n.tr("选择")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        action.targetPath = url.path
        if shouldRefreshTitle {
            action.title = "打开 \(url.lastPathComponent)"
        }
    }
}
