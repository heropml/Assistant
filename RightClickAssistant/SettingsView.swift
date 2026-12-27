import SwiftUI
import FinderSync

struct SettingsView: View {
    @AppStorage("hasSeenSetupGuideV1") private var hasSeenSetupGuide = false
    @ObservedObject private var appearance = SkinStore.shared
    private var skin: AssistantSkin { appearance.selection }
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.colorScheme) private var scheme
    @State private var showsSetupGuide = false
    var body: some View {
        Form {
            Section(L10n.tr("外观")) {
                HStack(spacing: 10) {
                    ForEach(AssistantSkin.allCases) { choice in
                        skinButton(choice)
                    }
                }
                .padding(.vertical, 4)
                Picker(selection: $appearance.colorMode) {
                    ForEach(AssistantColorMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    Label(L10n.tr("明暗模式"), systemImage: appearance.colorMode.symbol)
                }
                .pickerStyle(.segmented)
                .tint(skin.buttonTint)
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
        .frame(width: 560, height: min(712, (NSScreen.main?.visibleFrame.height ?? 772) - 60))
        .background { AssistantBackdrop(subdued: true) }
        .sheet(isPresented: $showsSetupGuide, onDismiss: { hasSeenSetupGuide = true }) { SetupGuideView() }
        .assistantTheme(skin)
    }

    private func skinButton(_ choice: AssistantSkin) -> some View {
        let selected = skin == choice
        let frame = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { appearance.selection = choice } label: {
            VStack(spacing: 7) {
                skinPreview(choice)
                    .clipShape(frame)
                    .overlay(frame.strokeBorder(selected ? choice.accent : .primary.opacity(0.15), lineWidth: selected ? 2 : 1))
                    .accessibilityHidden(true)
                HStack(spacing: 5) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? choice.accent : .secondary)
                    Text(choice.title)
                        .font(.callout.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func skinPreview(_ choice: AssistantSkin) -> some View {
        HStack(spacing: 5) {
            VStack(spacing: 5) {
                AssistantIcon(size: 20)
                Capsule().fill(choice.accent).frame(height: 4)
                Capsule().fill(.secondary.opacity(0.4)).frame(height: 3)
                Spacer(minLength: 0)
            }
            .padding(4)
            .frame(width: 28)
            .background(.background.opacity(0.48), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .trailing, spacing: 5) {
                Capsule().fill(choice.buttonTint).frame(width: 18, height: 6)
                VStack(spacing: 4) {
                    ForEach(0..<3) { _ in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).fill(choice.accent).frame(width: 6, height: 6)
                            Capsule().fill(.secondary.opacity(0.4)).frame(height: 3)
                        }
                    }
                }
                .padding(6)
                .background(choice.panelFill(dark: scheme == .dark), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(6)
        .frame(height: 72)
        .background { AssistantBackdrop() }
        .environment(\.assistantSkin, choice)
    }
}
