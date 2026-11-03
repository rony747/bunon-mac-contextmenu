import AppKit
import SwiftUI

@main
struct BunonContextApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        CLIRunner.runIfNeeded()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent()
        } label: {
            Image(systemName: "cursorarrow.click.2")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settingsWindow: NSWindow?
    private var pendingShow: DispatchWorkItem?
    /// Set when macOS delivers a menu request before launch has finished.
    private var handledOpenRequest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("App launched: \(CommandLine.arguments.joined(separator: " "))")
        Notifier.requestAuthorizationIfNeeded()
        refreshTerminalCatalog()
        ConfigStore.shared.syncToExtension()
        RequestBroker.cleanupStaleRequests()

        // A launch triggered by a menu request must stay in the background.
        // The URL event can arrive before or shortly after this callback, so
        // wait a moment and let any incoming request cancel the window.
        if !handledOpenRequest, !CommandLine.arguments.contains("--background") {
            let item = DispatchWorkItem { [weak self] in self?.showSettings() }
            pendingShow = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
        }
    }

    /// The extension is sandboxed and cannot ask LaunchServices which terminal
    /// apps exist, so record the answer in the shared config.
    private func refreshTerminalCatalog() {
        let installed = TerminalCatalog.installedDescriptors()
        let ids = installed.map(\.bundleID)
        var config = ConfigStore.shared.load()
        guard config.installedTerminalBundleIDs != ids else { return }
        config.installedTerminalBundleIDs = ids
        if config.defaultTerminalBundleID == nil {
            config.defaultTerminalBundleID = ids.first
        }
        ConfigStore.shared.save(config)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        handledOpenRequest = true
        pendingShow?.cancel()
        for url in urls where url.scheme == RequestBroker.scheme {
            handle(url)
        }
    }

    private func handle(_ url: URL) {
        guard url.host == "request" else {
            showSettings()
            return
        }
        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "id" })?
            .value
        guard let id else { return }
        Log.info("Handling Finder request \(id)")

        DispatchQueue.global(qos: .userInitiated).async {
            guard let request = RequestBroker.consumeRequest(id: id) else { return }
            if case .openSettings = request.action {
                DispatchQueue.main.async { self.showSettings() }
                return
            }
            let selection = request.selection.map { URL(fileURLWithPath: $0) }
            let target = request.target.map { URL(fileURLWithPath: $0) }
            ActionDispatcher.perform(request.action, selection: selection, target: target)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func showSettings() {
        // A terminal installed while the app is running should appear in the menu.
        refreshTerminalCatalog()
        NSApp.activate(ignoringOtherApps: true)
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Bunon Context"
        window.titlebarAppearsTransparent = false
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: SettingsView())
        window.setFrameAutosaveName("BunonSettingsWindow")
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}

struct MenuBarContent: View {
    var body: some View {
        Button("Bunon Context Settings…") {
            (NSApp.delegate as? AppDelegate)?.showSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button("Enable Finder Extension…") {
            ExtensionHelper.openExtensionSettings()
        }

        Button("Open Logs Folder") {
            NSWorkspace.shared.open(AppPaths.logsDirectory)
        }

        Divider()

        Button("Quit Bunon Context") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

enum ExtensionHelper {
    static func openExtensionSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.FinderSync",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}