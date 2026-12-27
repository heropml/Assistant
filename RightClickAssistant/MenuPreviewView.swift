import SwiftUI

struct MenuPreviewView: View {
    let configuration: AssistantConfiguration

    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.assistantSkin) private var skin
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var example: MenuExample = .markdown
    @State private var sampleURLs: [URL] = []
    @State private var isContainer = false
    @State private var sampleError: String?
    @State private var isDropTargeted = false
    @Namespace private var sampleSelection

    private var snapshot: MenuPreviewSnapshot {
        if sampleURLs.isEmpty {
            return MenuPreviewSnapshot(configuration: configuration, context: example.context)
        }
        return MenuPreviewSnapshot(configuration: configuration, urls: sampleURLs, isContainer: isContainer)
    }

    var body: some View {
        let preview = snapshot
        let artwork = MenuArtwork(skin: skin, bundle: .finderArtwork)
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "menubar.rectangle")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(skin.buttonTint.gradient, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("菜单预览")).font(skin.heading(size: 17))
                    Text(L10n.tr("切换示例或拖入文件，查看菜单和隐藏原因。预览不会执行动作。"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            samplePicker
            if let sampleError {
                Label(sampleError, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
                    .font(.callout)
            }
            HStack(alignment: .top, spacing: 22) {
                menuColumn(preview.menu, artwork: artwork)
                hiddenColumn(preview, artwork: artwork)
            }
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: example)
            HStack {
                Text(L10n.tr("一级菜单最多显示 %@ 个收藏，其余动作放在“右键助手”子菜单。", String(AssistantConfiguration.maximumTopLevelFavorites)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.tr("完成")) { dismiss() }
                    .assistantButton(prominent: true)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 780, height: min(576, (NSScreen.main?.visibleFrame.height ?? 636) - 60))
        .background { AssistantBackdrop(subdued: true) }
    }

    private var samplePicker: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(MenuExample.allCases) { choice in
                    let selected = sampleURLs.isEmpty && choice == example
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
                            example = choice
                            isContainer = false
                            sampleURLs = []
                            sampleError = nil
                        }
                    } label: {
                        sampleLabel(choice, selected: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .assistantGlassGroup(spacing: 12)
            .padding(4)
            .background(.secondary.opacity(0.09), in: Capsule())
            HStack(spacing: 12) {
                Image(systemName: sampleURLs.isEmpty ? "square.and.arrow.down" : "doc.on.doc")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                if sampleURLs.isEmpty {
                    Text(L10n.tr("拖入文件或文件夹，测试自己的菜单"))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("已选择 %@ 个项目", String(sampleURLs.count)))
                            .font(.callout.weight(.medium))
                        Text(sampleURLs.map(\.lastPathComponent).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(sampleURLs.map(\.path).joined(separator: "\n"))
                    }
                }
                Spacer()
                if sampleURLs.count == 1, Self.isDirectory(sampleURLs[0]) {
                    Toggle(L10n.tr("文件夹空白处"), isOn: $isContainer)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                }
                Button(L10n.tr("选择样例…")) { chooseSamples() }
                    .assistantButton()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isDropTargeted ? skin.accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isDropTargeted ? skin.accent : Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .allowsHitTesting(false)
            }
            .dropDestination(for: URL.self) { urls, _ in
                acceptSamples(urls)
            } isTargeted: { isDropTargeted = $0 }
        }
    }

    @ViewBuilder
    private func sampleLabel(_ choice: MenuExample, selected: Bool) -> some View {
        let label = Label(choice.title, systemImage: choice.symbol)
            .labelStyle(.titleAndIcon)
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Capsule())
        if !selected {
            label
        } else if #available(macOS 26, *) {
            label
                .foregroundStyle(.white)
                .glassEffect(.regular.tint(skin.buttonTint).interactive(), in: Capsule())
                .glassEffectID("sample", in: sampleSelection)
        } else {
            label.foregroundStyle(.white).background {
                Capsule().fill(skin.buttonTint)
                    .matchedGeometryEffect(id: "sample", in: sampleSelection)
            }
        }
    }

    private func menuColumn(_ menu: ActionMenu, artwork: MenuArtwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.tr("会显示 · %@", String(menu.visibleCount)), systemImage: "eye")
                .font(.headline)
            fittingScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if menu.visibleCount == 0 {
                        Text(L10n.tr("当前样例没有可显示的动作。"))
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                    ForEach(menu.favorites) { action in
                        actionRow(action, artwork: artwork)
                    }
                    if !menu.sections.isEmpty {
                        if !menu.favorites.isEmpty { Divider().padding(.vertical, 4) }
                        HStack {
                            menuLabel(L10n.tr("右键助手"), image: artwork.brandImage(pointSize: 16, language: language.selection))
                            Spacer()
                            Image(systemName: "chevron.down").foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(menu.sections.enumerated()), id: \.element.id) { index, section in
                                if index > 0 { Divider().padding(.vertical, 4) }
                                if let group = section.group {
                                    menuLabel(group.localizedTitle, image: artwork.symbolImage(
                                        named: group.symbolName, fallbackName: "folder.fill", description: group.localizedTitle
                                    ))
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                }
                                ForEach(section.actions) { action in
                                    actionRow(action, artwork: artwork)
                                }
                            }
                        }
                        .padding(.leading, 18)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .assistantGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func menuLabel(_ title: String, image: NSImage?) -> some View {
        Label {
            Text(title)
        } icon: {
            if let image {
                Image(nsImage: image)
                    .renderingMode(image.isTemplate ? .template : .original)
                    .resizable()
                    .frame(width: 16, height: 16)
            }
        }
    }

    private func actionRow(_ action: ConfiguredAction, artwork: MenuArtwork) -> some View {
        menuLabel(action.localizedTitle, image: artwork.menuImage(for: action, description: action.localizedTitle))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hiddenColumn(_ preview: MenuPreviewSnapshot, artwork: MenuArtwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.tr("已隐藏 · %@", String(preview.hiddenActions.count)), systemImage: "eye.slash")
                .font(.headline)
            fittingScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if preview.hiddenActions.isEmpty {
                        Label(L10n.tr("所有动作均符合当前样例。"), systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(preview.hiddenActions) { hidden in
                        VStack(alignment: .leading, spacing: 5) {
                            menuLabel(hidden.action.localizedTitle, image: artwork.menuImage(
                                for: hidden.action, description: hidden.action.localizedTitle
                            ))
                                .font(.callout.weight(.medium))
                            ForEach(Array(hidden.reasons.enumerated()), id: \.offset) { _, reason in
                                Text(reason.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .assistantPanel(radius: 18)
                .padding(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func fittingScrollView<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let rows = content()
        return ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
        }
    }

    private func chooseSamples() {
        let panel = NSOpenPanel()
        panel.title = L10n.tr("选择样例")
        panel.prompt = L10n.tr("预览")
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        _ = acceptSamples(panel.urls)
    }

    private func acceptSamples(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }) else {
            sampleError = L10n.tr("请选择本机上存在的文件或文件夹。")
            return false
        }
        isContainer = urls.count == 1 && Self.isDirectory(urls[0]) && (sampleURLs.isEmpty ? example == .background : isContainer)
        sampleURLs = urls
        sampleError = nil
        return true
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
