import SwiftUI
import FinderSync

struct SettingsView: View {
    @AppStorage("hasSeenSetupGuideV1") private var hasSeenSetupGuide = false
    @ObservedObject private var appearance = SkinStore.shared
    private var skin: AssistantSkin { appearance.selection }
    @ObservedObject private var language = LanguageStore.shared
    @State private var showsSetupGuide = false
    var body: some View {
        Form {
            Section(L10n.tr("外观")) {
                HStack(spacing: 16) {
                    ForEach(AssistantSkin.allCases) { choice in
                        skinButton(choice)
                    }
                }
                .padding(.vertical, 4)
            }
            Section(L10n.tr("界面语言")) {
                Picker(L10n.tr("语言"), selection: $language.selection) {
                    ForEach(AppLanguage.allCases) { choice in
                        Text(choice.nativeName).tag(choice)
                    }
                }
                Text(L10n.tr("界面和 Finder 菜单会即时切换。Dock 名称在重新打开应用后刷新。"))
                    .foregroundStyle(.secondary)
            }
            Section(L10n.tr("启用 Finder 扩展")) {
                FinderExtensionStatusView()
                Text(L10n.tr("点击下方按钮打开系统扩展管理界面，然后启用“右键助手扩展”。如果没有自动定位，可在“系统设置 → 通用 → 登录项与扩展”中查找 Finder 扩展。"))
                    .foregroundStyle(.secondary)
                Button(L10n.tr("打开登录项与扩展设置")) {
                    FIFinderSyncController.showExtensionManagementInterface()
                }
                Button(L10n.tr("查看启用向导与排查步骤")) {
                    showsSetupGuide = true
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding()
        .frame(width: 560, height: min(652, (NSScreen.main?.visibleFrame.height ?? 712) - 60))
        .background { AssistantBackdrop(subdued: true) }
        .sheet(isPresented: $showsSetupGuide, onDismiss: { hasSeenSetupGuide = true }) { SetupGuideView() }
        .environment(\.assistantSkin, skin)
    }

    private func skinButton(_ choice: AssistantSkin) -> some View {
        let selected = skin == choice
        let frame = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { appearance.selection = choice } label: {
            VStack(spacing: 7) {
                skinPreview(choice)
                    .clipShape(frame)
                    .overlay(frame.strokeBorder(selected ? Color.accentColor : .primary.opacity(0.15), lineWidth: selected ? 2 : 1))
                    .accessibilityHidden(true)
                HStack(spacing: 5) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    Text(choice.title).font(.body.weight(selected ? .medium : .regular))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func skinPreview(_ skin: AssistantSkin) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 6)
                .fill(.background.opacity(0.48))
                .frame(width: 44)
                .overlay(alignment: .top) {
                    Capsule().fill(Color.accentColor).frame(height: 6).padding(5)
                }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Capsule().fill(.primary.opacity(0.55)).frame(width: 38, height: 4)
                    Spacer()
                    Capsule().fill(Color.accentColor).frame(width: 26, height: 8)
                }
                VStack(spacing: 4) {
                    ForEach([Color.blue, .orange, .teal], id: \.self) { color in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
                            Capsule().fill(.secondary.opacity(0.40)).frame(height: 3)
                        }
                    }
                }
                .padding(6)
                .background(.background.opacity(skin == .moonlight ? 0.84 : 0.55), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(8)
        .frame(height: 76)
        .background { AssistantBackdrop().environment(\.assistantSkin, skin) }
    }
}
