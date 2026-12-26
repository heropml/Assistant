import SwiftUI

struct GroupEditorContext: Identifiable {
    let id = UUID()
    var group: ActionGroup
    var isNew: Bool
}

struct GroupEditor: View {
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var group: ActionGroup
    let isNew: Bool
    let onSave: (ActionGroup) -> Bool
    @State private var saveConflict = false

    init(group: ActionGroup, isNew: Bool, onSave: @escaping (ActionGroup) -> Bool) {
        _group = State(initialValue: group)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField(L10n.tr("分组名称"), text: Binding(get: { group.localizedTitle }, set: { group.title = $0 }))
                TextField(L10n.tr("SF Symbol 图标"), text: $group.symbolName)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Divider()
            HStack {
                Spacer()
                Button(L10n.tr("取消")) { dismiss() }
                    .assistantButton()
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? L10n.tr("创建") : L10n.tr("保存")) {
                    group.title = group.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    group.symbolName = group.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if group.symbolName.isEmpty { group.symbolName = "folder" }
                    if onSave(group) { dismiss() } else { saveConflict = true }
                }
                .assistantButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .disabled(group.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .controlSize(.large)
            .padding(16)
        }
        .frame(width: 460, height: 210)
        .background { AssistantBackdrop(subdued: true) }
        .alert(L10n.tr("配置已更改，草稿尚未保存"), isPresented: $saveConflict) {
            Button(L10n.tr("好"), role: .cancel) {}
        } message: {
            Text(L10n.tr("请复制要保留的内容，然后取消编辑，重新打开最新配置。"))
        }
    }
}
