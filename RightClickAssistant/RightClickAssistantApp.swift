import AppKit
import SwiftUI

@main
struct RightClickAssistantApp: App {
    @ObservedObject private var language = LanguageStore.shared
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var applicationDelegate
    @State private var isMenuBarExtraInserted = true
    private var store: ActionStore { applicationDelegate.store }

    var body: some Scene {
        WindowGroup(L10n.tr("右键助手"), id: "main") {
            ContentView()
                .environmentObject(store)
                .environment(\.locale, language.locale)
                .frame(minWidth: 820, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
                .environmentObject(store)
                .environment(\.locale, language.locale)
                .onAppear { store.keepRunning() }
        }

        MenuBarExtra(isInserted: $isMenuBarExtraInserted) {
            AssistantMenuBarContent()
                .environmentObject(store)
                .environment(\.locale, language.locale)
        } label: {
            AssistantMenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
private final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    let store = ActionStore()
    private var initialLaunchResolved = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.appearance = SkinStore.shared.colorMode.appearance
        // SwiftUI creates a WindowGroup scene before delivering URLs, even
        // when Finder requests a background launch. Intercept the URL first.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleFinderURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !initialLaunchResolved else { return }
        let isDefaultLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        // An execution event can arrive on either side of didFinishLaunching.
        // Only a regular launch or a restored window needs foreground UI.
        guard isDefaultLaunch || NSApp.windows.contains(where: { $0.canBecomeMain && $0.isVisible }) else { return }
        presentUserInterface()
    }

    @objc private func handleFinderURL(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        guard let value = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: value) else { return }
        let backgroundLaunch = !initialLaunchResolved
        initialLaunchResolved = true
        store.handleExecutionURL(url, terminateAfterExecution: backgroundLaunch)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presentUserInterface()
        return true
    }

    private func presentUserInterface() {
        initialLaunchResolved = true
        store.keepRunning()
        let application = NSApplication.shared
        SkinStore.shared.updateDockIcon()
        application.setActivationPolicy(.regular)
        application.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
        application.activate(ignoringOtherApps: true)
    }
}

private struct AssistantMenuBarLabel: View {
    @ObservedObject private var appearance = SkinStore.shared
    @ObservedObject var store: ActionStore

    var body: some View {
        HStack(spacing: 4) {
            Image(appearance.selection.menuMark, bundle: .finderArtwork)
                .accessibilityLabel(L10n.tr("右键助手"))
            if store.runningExecutionCount > 0 {
                Text("\(store.runningExecutionCount)")
            }
        }
    }
}

private struct AssistantMenuBarContent: View {
    @ObservedObject private var language = LanguageStore.shared
    @ObservedObject private var appearance = SkinStore.shared
    @EnvironmentObject private var store: ActionStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !store.executions.isEmpty {
            Text(store.runningExecutionCount > 0 ? L10n.tr("正在执行 %@ 个动作", String(describing: store.runningExecutionCount)) : L10n.tr("最近执行"))
            ForEach(Array(store.executions.prefix(5))) { execution in
                Text(execution.summary)
            }
            Divider()
        }
        Button {
            showMainWindow()
        } label: {
            Label(L10n.tr("打开右键助手"), systemImage: "macwindow")
        }
        .keyboardShortcut("o")

        Menu(L10n.tr("外观"), systemImage: appearance.colorMode.symbol) {
            AppearanceMenuItems(appearance: appearance)
        }

        SettingsLink {
            Label(L10n.tr("扩展设置…"), systemImage: "gearshape")
        }

        Divider()

        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Label(L10n.tr("退出右键助手"), systemImage: "power")
        }
        .keyboardShortcut("q")
    }

    private func showMainWindow() {
        store.keepRunning()
        let application = NSApplication.shared
        SkinStore.shared.updateDockIcon()
        application.setActivationPolicy(.regular)
        if let window = application.windows.first(where: { AppLanguage.allCases.map(\.appName).contains($0.title) }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        application.activate(ignoringOtherApps: true)
    }
}
