import Cocoa
import FinderSync

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    private var pendingActions: [MenuAction] = []
    private let workQueue = DispatchQueue(label: "com.bunon.context.finder-actions", qos: .userInitiated)
    private var volumeObservers: [NSObjectProtocol] = []
    private lazy var menuIcon: NSImage? = {
        guard let host = AppPaths.hostAppBundleURL else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: host.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }()

    override init() {
        super.init()
        applySystemAppearance()
        Log.info("FinderSync extension initialised (appearance=\(NSApp.effectiveAppearance.name.rawValue))")
        observeVolumeChanges()
        updateMonitoredDirectories()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in volumeObservers {
            center.removeObserver(observer)
        }
    }

    /// Finder Sync monitoring does not cross file-system boundaries, so a
    /// root-only directory list misses every other mounted volume. Watch all
    /// visible volumes and follow mounts, renames and unmounts at runtime.
    private func observeVolumeChanges() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]
        for name in names {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateMonitoredDirectories()
            }
            volumeObservers.append(observer)
        }
    }

    private func updateMonitoredDirectories() {
        var directories: Set<URL> = [URL(fileURLWithPath: "/", isDirectory: true)]
        if let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil,
            options: [.skipHiddenVolumes]
        ) {
            directories.formUnion(volumes.map(\.standardizedFileURL))
        }
        FIFinderSyncController.default().directoryURLs = directories
        Log.info("Monitoring \(directories.count) directories: \(directories.map(\.path).sorted().joined(separator: ", "))")
    }

    /// Finder menus are drawn from this process, so template symbol images are
    /// tinted with this app's appearance. Keep it in sync with the system theme,
    /// otherwise the icons render black inside a dark menu.
    private func applySystemAppearance() {
        let dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    override var toolbarItemName: String { "Bunon Context" }
    override var toolbarItemToolTip: String { "Bunon Context — new files, conversions and terminal" }
    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "cursorarrow.click.2", accessibilityDescription: "Bunon Context")
            ?? NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: "Bunon Context")
            ?? NSImage()
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }
        applySystemAppearance()

        let controller = FIFinderSyncController.default()
        let selection = controller.selectedItemURLs() ?? []
        let target = controller.targetedURL()
        Log.info("Menu requested: kind=\(menuKind.rawValue) selection=\(selection.count) target=\(target?.path ?? "nil")")

        let config = ConfigStore.shared.load()
        let input = MenuBuildInput(
            selection: selection,
            target: target,
            config: config,
            // The sandbox cannot enumerate installed apps; use the list the host
            // last mirrored into the config.
            terminals: TerminalCatalog.descriptors(for: config.installedTerminalBundleIDs),
            // ffmpeg runs in the host app and the sandbox cannot probe for it;
            // the host mirrors what it found into the shared config.
            ffmpegAvailable: config.ffmpegAvailable,
            imageFormats: config.supportedImageFormats.compactMap { ImageFormat(rawValue: $0) },
            videoFormats: config.supportedVideoFormats.compactMap { VideoFormat(rawValue: $0) },
            appIcon: menuIcon
        )
        let result = MenuBuilder(
            input: input,
            target: self,
            action: #selector(handleMenuAction(_:))
        ).build()
        pendingActions = result.actions
        return result.menu
    }

    @objc private func handleMenuAction(_ sender: NSMenuItem) {
        let index = sender.tag - 1
        guard index >= 0, index < pendingActions.count else {
            Log.error("Menu action with unknown tag \(sender.tag)")
            return
        }
        let action = pendingActions[index]
        let controller = FIFinderSyncController.default()
        let selection = controller.selectedItemURLs() ?? []
        let target = controller.targetedURL()
        Log.info("Menu action: \(action.debugDescription) selection=\(selection.count)")

        // Copy Path is instant and needs no file access.
        if action == .copyPath {
            copyPaths(selection: selection, target: target)
            return
        }

        workQueue.async {
            let request = ContextRequest(
                action: action,
                selection: selection.map(\.path),
                target: target?.path
            )
            guard let url = RequestBroker.submit(request) else {
                Log.error("Could not queue menu action")
                return
            }
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func copyPaths(selection: [URL], target: URL?) {
        let paths: [String]
        if selection.isEmpty, let target {
            paths = [target.path]
        } else {
            paths = selection.map(\.path)
        }
        guard !paths.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
    }
}
