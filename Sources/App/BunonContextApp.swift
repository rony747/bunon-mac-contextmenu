import AppKit
import ServiceManagement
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

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private var jobsWindow: NSWindow?
    private var pendingShow: DispatchWorkItem?
    /// Set when macOS delivers a menu request before launch has finished.
    private var handledOpenRequest = false
    private var jobObserver: NSObjectProtocol?
    private var jobsViewerActive = false

    override init() {
        super.init()
        jobObserver = DistributedNotificationCenter.default().addObserver(
            forName: JobNotifications.didStart,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            DispatchQueue.main.async {
                guard ConfigStore.shared.load().showProgressWindow else { return }
                let fileCount = notification.userInfo?["fileCount"] as? Int ?? 1
                guard fileCount > 1 else { return }
                self?.showJobs()
            }
        }
    }

    deinit {
        if let jobObserver {
            DistributedNotificationCenter.default().removeObserver(jobObserver)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("App launched: \(CommandLine.arguments.joined(separator: " "))")
        Notifier.requestAuthorizationIfNeeded()
        refreshHostCapabilities()
        ConfigStore.shared.syncToExtension()
        RequestBroker.cleanupStaleRequests()

        // A launch triggered by a menu request must stay in the background.
        // The URL event can arrive before or shortly after this callback, so
        // wait a moment and let any incoming request cancel the window.
        // When Launch at Login is on, the system launch stays quiet in the
        // menu bar; clicking the app again still opens Settings through
        // applicationShouldHandleReopen.
        let launchesQuietly = CommandLine.arguments.contains("--background")
            || SMAppService.mainApp.status == .enabled
        if !handledOpenRequest, !launchesQuietly {
            let item = DispatchWorkItem { [weak self] in self?.showSettings() }
            pendingShow = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
        }
    }

    /// The extension is sandboxed and cannot ask LaunchServices which terminal
    /// apps exist or probe for ffmpeg, so mirror the host's answers into config.
    private func refreshHostCapabilities() {
        let current = ConfigStore.shared.load()
        let refreshed = HostCapabilities.refreshed(current, includeTerminals: true)
        ConfigStore.shared.save(refreshed.config)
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
        refreshHostCapabilities()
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

    func showJobs() {
        JobCenter.shared.refresh()
        NSApp.activate(ignoringOtherApps: true)
        if let window = jobsWindow {
            window.makeKeyAndOrderFront(nil)
            activateJobsViewerIfNeeded()
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Conversion Jobs"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: JobsView())
        window.setFrameAutosaveName("BunonJobsWindow")
        jobsWindow = window
        window.makeKeyAndOrderFront(nil)
        activateJobsViewerIfNeeded()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === jobsWindow else { return }
        if jobsViewerActive {
            jobsViewerActive = false
            JobCenter.shared.viewerDidDisappear()
        }
    }

    private func activateJobsViewerIfNeeded() {
        guard !jobsViewerActive else { return }
        jobsViewerActive = true
        JobCenter.shared.viewerDidAppear()
    }
}

/// Host-only facts the sandboxed extension needs to build an honest menu.
enum HostCapabilities {
    static func refreshed(_ config: AppConfig, includeTerminals: Bool) -> (config: AppConfig, changed: Bool) {
        var updated = config
        var changed = false

        if includeTerminals {
            let ids = TerminalCatalog.installedDescriptors().map(\.bundleID)
            if updated.installedTerminalBundleIDs != ids {
                updated.installedTerminalBundleIDs = ids
                changed = true
            }
            if let current = updated.defaultTerminalBundleID {
                if !ids.contains(current) {
                    updated.defaultTerminalBundleID = ids.first
                    changed = true
                }
            } else if let first = ids.first {
                updated.defaultTerminalBundleID = first
                changed = true
            }
        }

        let capabilities = ConversionCapabilities.detect(config: updated)
        if updated.ffmpegAvailable != capabilities.ffmpegAvailable {
            updated.ffmpegAvailable = capabilities.ffmpegAvailable
            changed = true
        }
        let imageFormats = capabilities.imageFormats.map(\.rawValue)
        if updated.supportedImageFormats != imageFormats {
            updated.supportedImageFormats = imageFormats
            changed = true
        }
        let videoFormats = capabilities.videoFormats.map(\.rawValue)
        if updated.supportedVideoFormats != videoFormats {
            updated.supportedVideoFormats = videoFormats
            changed = true
        }

        return (updated, changed)
    }
}

struct MenuBarContent: View {
    @ObservedObject private var jobs = JobCenter.shared

    var body: some View {
        Button("Bunon Context Settings…") {
            (NSApp.delegate as? AppDelegate)?.showSettings()
        }
        .keyboardShortcut(",")

        Button(jobs.hasActiveJobs
               ? "Conversion Jobs (\(jobs.activeJobs.count) running)…"
               : "Conversion Jobs…") {
            showJobs()
        }

        if let active = jobs.activeJobs.first {
            if jobs.activeJobs.count == 1 {
                Button("\(active.title) — \(percent(active))%") {
                    showJobs()
                }
                Button("Cancel \(active.title)") {
                    jobs.cancel(active)
                }
            } else {
                Button("Cancel All Running Jobs") {
                    jobs.cancelAll()
                }
            }
        }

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

    private func showJobs() {
        (NSApp.delegate as? AppDelegate)?.showJobs()
    }

    private func percent(_ job: ConversionJobStatus) -> Int {
        Int((job.fractionCompleted * 100).rounded())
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
