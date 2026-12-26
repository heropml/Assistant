import SwiftUI

struct ActionSidebar: View {
    @EnvironmentObject private var store: ActionStore
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selection
    @Binding var filter: ActionFilter
    let onAddGroup: () -> Void
    let onEditGroup: (ActionGroup) -> Void
    let onDeleteGroup: (ActionGroup) -> Void
    let onPreview: () -> Void
    @State private var dropTarget: ActionFilter?

    var body: some View {
        let counts = Dictionary(grouping: store.actions, by: \.groupID).mapValues(\.count)
        let enabled = store.actions.filter(\.isEnabled).count
        VStack(spacing: 12) {
            navigation(counts: counts, enabled: enabled)
                .assistantGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))

            Button(action: onPreview) {
                HStack(spacing: 9) {
                    Image(systemName: "menubar.rectangle")
                        .font(.system(size: 17, weight: .medium))
                    Text(L10n.tr("菜单预览")).font(.body.weight(.semibold))
                    Spacer(minLength: 0)
                    Text("⌘P")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 19)
                .frame(height: 48)
                .contentShape(Capsule())
                .assistantGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("p")
        }
        .frame(width: 222)
        .padding(.top, 22)
    }

    private func navigation(counts: [String?: Int], enabled: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("右键助手"))
                        .font(.system(size: language.selection == .english ? 14 : 18, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.83)
                    Text("v\(AppVersion.current)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 17)
            .padding(.bottom, 22)

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    row(.all, symbol: "square.grid.2x2.fill", color: .blue, count: store.actions.count)
                    row(.enabled, symbol: "checkmark.circle.fill", color: .green, count: enabled)
                    row(.favorites, symbol: "star.fill", color: .orange, count: store.actions.filter(\.isFavorite).count)
                    row(.disabled, symbol: "pause.circle.fill", color: .gray, count: store.actions.count - enabled)
                    Divider().padding(.horizontal, 10).padding(.vertical, 12)
                    HStack {
                        Text(L10n.tr("菜单分组"))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(action: onAddGroup) {
                            Image(systemName: "plus")
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isConfigurationReadOnly)
                        .accessibilityLabel(L10n.tr("新建分组"))
                        .help(L10n.tr("新建分组"))
                    }
                    .padding(.horizontal, 10)
                    ForEach(store.groups) { group in
                        groupRow(group, count: counts[group.id] ?? 0)
                            .draggable("group:" + group.id)
                    }
                    groupRow(nil, count: counts[nil] ?? 0)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }

    private func row(_ scope: ActionFilter, symbol: String, color: Color, count: Int, group: ActionGroup? = nil) -> some View {
        let selected = filter == scope
        let title = scope.title(in: store.groups)
        return HStack(spacing: 4) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { filter = scope }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .frame(width: 18)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(selected ? (scheme == .dark ? Color.white : .accentColor) : color)
                    Text(title)
                        .fontWeight(selected ? .semibold : .regular)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(String(count))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(selected ? Color.primary : .secondary)
                        .contentTransition(.numericText())
                }
                .padding(.vertical, 2)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let group {
                Menu {
                    Button(L10n.tr("编辑"), systemImage: "pencil") { onEditGroup(group) }
                    Button(L10n.tr("向前移动"), systemImage: "arrow.up") { store.moveGroup(group, by: -1) }
                        .disabled(!store.canMoveGroup(group, by: -1))
                    Button(L10n.tr("向后移动"), systemImage: "arrow.down") { store.moveGroup(group, by: 1) }
                        .disabled(!store.canMoveGroup(group, by: 1))
                    Divider()
                    Button(L10n.tr("删除分组"), systemImage: "trash", role: .destructive) { onDeleteGroup(group) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 18, height: 24)
                }
                .menuStyle(.borderlessButton)
                .disabled(store.isConfigurationReadOnly)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L10n.tr("“%@”更多操作", title))
            }
        }
        .padding(.horizontal, 11)
        .background {
            if selected {
                Capsule()
                    .fill(.white.opacity(scheme == .dark ? 0.16 : 0.62))
                    .matchedGeometryEffect(id: "selection", in: selection)
            }
        }
        .overlay {
            if dropTarget == scope { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) }
        }
    }

    private func groupRow(_ group: ActionGroup?, count: Int) -> some View {
        let scope = ActionFilter.group(group?.id)
        return row(scope, symbol: group?.symbolName ?? "tray", color: .secondary, count: count, group: group)
            .help(L10n.tr("拖入动作来更改分组，拖动分组可排序。"))
            .dropDestination(for: String.self) { values, _ in
                guard !store.isConfigurationReadOnly, let value = values.first else { return false }
                if value.hasPrefix("action:") {
                    return store.assign(actionID: String(value.dropFirst("action:".count)), toGroup: group?.id)
                }
                guard let group, value.hasPrefix("group:") else { return false }
                store.moveGroup(groupID: String(value.dropFirst("group:".count)), to: group.id)
                return true
            } isTargeted: { active in
                dropTarget = active ? scope : nil
            }
    }
}
