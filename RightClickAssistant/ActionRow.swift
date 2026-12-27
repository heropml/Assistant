import SwiftUI

struct ActionRow: View {
    @ObservedObject private var language = LanguageStore.shared
    @EnvironmentObject private var store: ActionStore
    @Environment(\.assistantSkin) private var skin
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let action: ConfiguredAction
    let groupTitle: String
    let compact: Bool
    let allowsReordering: Bool
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: (ConfiguredAction) -> Void
    @State private var pendingDeletion: ConfiguredAction?
    @State private var isHovered = false
    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .frame(width: 12)
                .foregroundStyle(.tertiary)
                .opacity(isHovered ? 1 : 0.65)
                .help(L10n.tr("拖动排序或移入分组"))

            Button(action: onEdit) {
                HStack(spacing: 14) {
                    actionIcon
                    VStack(alignment: .leading, spacing: 5) {
                        Text(action.localizedTitle)
                            .font(.system(size: 14, weight: skin == .aurora ? .semibold : .medium))
                            .lineLimit(1)
                        Text([groupTitle, detail, contextSummary].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                    Text(action.kind.title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(action.localizedTitle + "\n" + action.detail + "\n" + contextSummary)

            Button {
                store.setFavorite(!action.isFavorite, for: action)
            } label: {
                Image(systemName: action.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(action.isFavorite ? .orange : .secondary)
                    .frame(width: 24, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(action.isFavorite ? L10n.tr("取消收藏") : L10n.tr("收藏动作"))
            .accessibilityLabel(action.isFavorite ? L10n.tr("取消收藏“%@”", action.localizedTitle) : L10n.tr("收藏“%@”", action.localizedTitle))

            Toggle("", isOn: Binding(
                get: { action.isEnabled },
                set: { store.setEnabled($0, for: action) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel(L10n.tr("启用“%@”", action.localizedTitle))

            Menu {
                Button(L10n.tr("编辑"), systemImage: "slider.horizontal.3", action: onEdit)
                Button(L10n.tr("复制动作…"), systemImage: "plus.square.on.square", action: onDuplicate)
                Divider()
                Button(L10n.tr("上移"), systemImage: "arrow.up") { store.move(action, by: -1) }
                    .disabled(!allowsReordering || !store.canMove(action, by: -1))
                Button(L10n.tr("下移"), systemImage: "arrow.down") { store.move(action, by: 1) }
                    .disabled(!allowsReordering || !store.canMove(action, by: 1))
                Divider()
                Button(L10n.tr("删除"), systemImage: "trash", role: .destructive) {
                    pendingDeletion = action
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 22, height: 26)
            }
            .menuStyle(.borderlessButton)
            .tint(nil as Color?)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L10n.tr("“%@”更多操作", action.localizedTitle))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 11 : 16)
        .background(hoverColor, in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 15).strokeBorder(skin.accent, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .draggable("action:" + action.id)
        .dropDestination(for: String.self) { values, _ in
            guard allowsReordering, let value = values.first, value.hasPrefix("action:") else { return false }
            store.move(actionID: String(value.dropFirst("action:".count)), to: action.id)
            return true
        } isTargeted: { active in
            isDropTargeted = active && allowsReordering
        }
        .confirmationDialog(
            L10n.tr("删除动作“%@”？", pendingDeletion?.localizedTitle ?? ""),
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { original in
            Button(L10n.tr("删除"), role: .destructive) { onDelete(original) }
            Button(L10n.tr("取消"), role: .cancel) {}
        } message: { _ in
            Text(L10n.tr("此操作会立即写入 Finder 配置。"))
        }
    }

    private var hoverColor: Color {
        if isDropTargeted { return skin.accent.opacity(0.14) }
        guard isHovered else { return .clear }
        return skin == .moonlight ? .primary.opacity(0.055) : skin.accent.opacity(0.08)
    }

    private var detail: String {
        switch action.kind {
        case .builtIn:
            return action.builtInOperation == .copyPath ? action.pathCopyFormat.title : ""
        case .application, .terminal:
            return action.targetPath.map { URL(fileURLWithPath: $0, isDirectory: true).lastPathComponent } ?? action.detail
        case .shell, .appleScript:
            return L10n.tr("超时 %@ 秒", String(action.effectiveScriptTimeout))
        case .template:
            return ".\(action.normalizedTemplateExtension)"
        case .directory:
            return action.detail
        }
    }

    private var actionIcon: some View {
        Group {
            switch action.iconSource(for: skin) {
            case .illustration(let asset):
                Image(asset, bundle: .finderArtwork).resizable().scaledToFit()
            case .application(let url):
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit()
            case .symbol(let name):
                let valid = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
                symbolTile(Image(systemName: valid ? name : action.fallbackSymbolName))
            }
        }
        .frame(width: 40, height: 40)
        .saturation(action.isEnabled ? 1 : 0)
        .opacity(action.isEnabled ? 1 : 0.6)
    }

    @ViewBuilder
    private func symbolTile(_ symbol: Image) -> some View {
        let dark = scheme == .dark
        switch skin {
        case .moonlight:
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            symbol
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(contrast == .increased ? Color.primary : kindColor)
                .frame(width: 36, height: 36)
                .background(kindColor.opacity(dark ? 0.15 : 0.08), in: shape)
                .background(Color(nsColor: .controlBackgroundColor).gradient, in: shape)
                .overlay {
                    shape.strokeBorder(LinearGradient(
                        colors: [.white.opacity(dark ? 0.24 : 0.92), kindColor.opacity(0.18)],
                        startPoint: .top, endPoint: .bottom
                    ))
                }
                .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
        case .aurora:
            let cyan = Color(rgb: AssistantSkin.neon.cyan)
            let pink = Color(rgb: AssistantSkin.neon.pink)
            let violet = Color(rgb: AssistantSkin.neon.violet)
            symbol
                .font(.system(size: 19, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(cyan, pink, violet)
                .frame(width: 34, height: 34)
                .background(Color(rgb: 0x080B18), in: AuroraTile())
                .overlay {
                    AuroraTile().stroke(LinearGradient(colors: [pink, violet, cyan],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.8)
                }
        case .pine, .sunset:
            let pine = skin == .pine
            let shape = RoundedRectangle(cornerRadius: pine ? 12 : 18, style: .continuous)
            let highlight = Color(rgb: pine ? 0x56B9A1 : 0xFFAB62)
            let shadow = Color(rgb: pine ? 0x00544D : 0x98234E)
            symbol
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: shadow.opacity(0.5), radius: 1, y: 1)
                .frame(width: 36, height: 36)
                .background {
                    LinearGradient(colors: [highlight, skin.buttonTint, shadow],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(alignment: .bottom) {
                            Ellipse().fill(.white.opacity(0.12))
                                .frame(width: 54, height: 28)
                                .offset(x: pine ? 12 : 0, y: 17)
                        }
                        .clipShape(shape)
                }
                .overlay(shape.strokeBorder(.white.opacity(0.35)))
                .shadow(color: shadow.opacity(0.2), radius: 2, y: 1)
        }
    }

    private var kindColor: Color {
        switch action.kind {
        case .builtIn:
            switch action.builtInOperation {
            case .copyPath: .blue
            case .copyName: .indigo
            case .cut: .pink
            case .paste: .orange
            case nil: .gray
            }
        case .application: .purple
        case .terminal: .green
        case .directory: .orange
        case .template: .teal
        case .shell: .mint
        case .appleScript: .pink
        }
    }

    private var contextSummary: String {
        var parts: [String] = []
        if action.conditions.allowsFiles { parts.append(L10n.tr("文件")) }
        if action.conditions.allowsFolders { parts.append(L10n.tr("文件夹")) }
        if action.conditions.allowsContainer { parts.append(L10n.tr("空白处")) }
        if parts.count == 3 { parts = [L10n.tr("全部位置")] }
        if action.conditions.allowsFiles && !action.conditions.fileExtensions.isEmpty {
            parts.append(action.conditions.fileExtensions.map { ".\($0)" }.joined(separator: "/"))
        }
        if !action.conditions.pathPrefixes.isEmpty { parts.append(L10n.tr("限定目录")) }
        return parts.joined(separator: language.selection == .english ? ", " : "、")
    }
}

// Match the clipped corners of the three illustrated menu actions.
private struct AuroraTile: Shape {
    func path(in rect: CGRect) -> Path {
        let cut = min(rect.width, rect.height) * 0.145
        var path = Path()
        path.addLines([
            CGPoint(x: rect.minX + cut, y: rect.minY), CGPoint(x: rect.maxX - cut, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY + cut), CGPoint(x: rect.maxX, y: rect.maxY - cut),
            CGPoint(x: rect.maxX - cut, y: rect.maxY), CGPoint(x: rect.minX + cut, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY - cut), CGPoint(x: rect.minX, y: rect.minY + cut)
        ])
        path.closeSubpath()
        return path
    }
}
