import Cocoa
import FinderSync

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    private var pendingActions: [MenuAction] = []
    private let workQueue = DispatchQueue(label: "com.bunon.context.finder-actions", qos: .userInitiated)

    override init() {
        super.init()
        applySystemAppearance()
        Log.info("FinderSync extension initialised (appearance=\(NSApp.effectiveAppearance.name.rawValue))")
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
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
            // ffmpeg runs in the host app; the sandboxed extension cannot probe
            // for it, so never hide the video commands here.
            ffmpegAvailable: true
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
