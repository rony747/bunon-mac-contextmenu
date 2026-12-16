import AppKit
import Foundation

/// Everything the Finder extension can be asked to do from its context menu.
enum MenuAction: Codable, Equatable {
    case newFile(NewFileType)
    case convertImages(ImageFormat)
    case convertVideos(VideoFormat)
    case setImageQuality(Int)
    case setImageScale(Double)
    case setVideoQuality(Int)
    case setVideoScale(Double)
    case openTerminal(String)
    case copyPath
    case customAction(String)
    case openSettings

    var debugDescription: String {
        switch self {
        case .newFile(let type): return "newFile(\(type.rawValue))"
        case .convertImages(let format): return "convertImages(\(format.rawValue))"
        case .convertVideos(let format): return "convertVideos(\(format.rawValue))"
        case .setImageQuality(let value): return "setImageQuality(\(value))"
        case .setImageScale(let value): return "setImageScale(\(value))"
        case .setVideoQuality(let value): return "setVideoQuality(\(value))"
        case .setVideoScale(let value): return "setVideoScale(\(value))"
        case .openTerminal(let id): return "openTerminal(\(id))"
        case .copyPath: return "copyPath"
        case .customAction(let id): return "customAction(\(id))"
        case .openSettings: return "openSettings"
        }
    }
}

struct MenuBuildResult {
    let menu: NSMenu
    let actions: [MenuAction]
}

struct MenuBuildInput {
    var selection: [URL]
    var target: URL?
    var config: AppConfig
    var terminals: [TerminalDescriptor] = TerminalCatalog.installedDescriptors()
    var ffmpegAvailable: Bool = FFmpegLocator.locate() != nil
    var imageFormats: [ImageFormat] = ImageFormat.allCases
    var videoFormats: [VideoFormat] = VideoFormat.allCases
    var appIcon: NSImage?
}

/// Builds the Finder context menu. Kept free of FinderSync so it can be
/// exercised from the command line and from tests.
final class MenuBuilder {
    private let input: MenuBuildInput
    private let target: AnyObject?
    private let action: Selector?
    private var actions: [MenuAction] = []

    init(input: MenuBuildInput, target: AnyObject? = nil, action: Selector? = nil) {
        self.input = input
        self.target = target
        self.action = action
    }

    func build() -> MenuBuildResult {
        let config = input.config
        let title = displayTitle(config.menuTitle)
        let rootMenu = NSMenu(title: title)

        // Converting the selection is the primary action when the selection
        // supports it, so put it above the New menu in that case.
        let convertMenu = config.showConvertMenu ? convertItem() : nil
        let newFileMenu: NSMenuItem? = {
            guard config.showNewMenu, let directory = newFileDirectory() else { return nil }
            return newFileItem(directory: directory)
        }()
        if let convertMenu { rootMenu.addItem(convertMenu) }
        if let newFileMenu { rootMenu.addItem(newFileMenu) }
        if config.showTerminalMenu, let directory = terminalDirectory() {
            rootMenu.addItem(terminalItem(directory: directory))
        }
        if config.showCopyPath, !input.selection.isEmpty || input.target != nil {
            let item = makeItem(title: "Copy Path", symbol: "doc.on.doc", action: .copyPath)
            rootMenu.addItem(item)
        }
        addCustomActions(to: rootMenu)
        if config.showSettingsItem {
            if rootMenu.items.count > 0 { rootMenu.addItem(.separator()) }
            rootMenu.addItem(makeItem(title: "Bunon Context Settings…", symbol: "gearshape", action: .openSettings))
        }

        // An empty top level entry would show a dead menu in Finder.
        let menu = NSMenu(title: title)
        if !rootMenu.items.isEmpty {
            let rootItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            rootItem.image = input.appIcon ?? symbol("cursorarrow.click.2")
            rootItem.submenu = rootMenu
            menu.addItem(rootItem)
        }

        return MenuBuildResult(menu: menu, actions: actions)
    }

    /// Finder cannot render a nameless root item.
    private func displayTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Bunon Context" : trimmed
    }

    // MARK: - New

    private func newFileDirectory() -> URL? {
        if input.selection.count == 1, FileKind.detect(input.selection[0]) == .folder {
            return input.selection[0]
        }
        if let target = input.target, FileKind.detect(target) == .folder {
            return target
        }
        if let first = input.selection.first, FileKind.detect(first) != .folder {
            return first.deletingLastPathComponent()
        }
        return input.target
    }

    private func newFileItem(directory: URL) -> NSMenuItem? {
        let item = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
        item.image = symbol("plus.square.on.square")
        let submenu = NSMenu(title: "New")
        item.submenu = submenu

        let enabled = Set(input.config.enabledNewFileTypes)
        for type in NewFileType.allCases where enabled.contains(type.rawValue) {
            submenu.addItem(makeItem(
                title: "\(type.displayName)  .\(type.fileExtension)",
                symbol: type.systemSymbol,
                action: .newFile(type)
            ))
        }
        if submenu.items.isEmpty { return nil }
        return item
    }

    // MARK: - Convert

    private func convertItem() -> NSMenuItem? {
        let plan = ConversionSelection(selection: input.selection)
        guard plan.hasImages || plan.hasVideos else { return nil }

        let item = NSMenuItem(title: "Convert", action: nil, keyEquivalent: "")
        item.image = symbol("arrow.triangle.2.circlepath")
        let submenu = NSMenu(title: "Convert")
        item.submenu = submenu

        if plan.isMixedMedia {
            // With both kinds selected, keep the categories separate so it is
            // clear which files each format choice applies to.
            if let imageMenu = imageMenu(for: plan) {
                submenu.addItem(submenuItem(title: "Image", symbol: "photo", submenu: imageMenu))
            }
            if let videoMenu = videoMenu(for: plan) {
                submenu.addItem(submenuItem(title: "Video", symbol: "film", submenu: videoMenu))
            }
            if !submenu.items.isEmpty {
                submenu.addItem(.separator())
                submenu.addItem(informationalItem("Mixed selection — image and video files convert separately"))
            }
            addSkippedItemsNote(to: submenu, plan: plan)
        } else if plan.hasImages {
            // A single media kind needs no extra category level. The target
            // formats themselves say what the selection will become.
            if addImageTargets(for: plan, to: submenu) {
                addImageSettings(to: submenu)
            } else {
                submenu.addItem(imageUnavailableItem())
            }
            addSkippedItemsNote(to: submenu, plan: plan)
        } else if plan.hasVideos {
            if input.ffmpegAvailable, addVideoTargets(for: plan, to: submenu) {
                addVideoSettings(to: submenu)
            } else {
                submenu.addItem(videoUnavailableItem())
            }
            addSkippedItemsNote(to: submenu, plan: plan)
        }

        guard !submenu.items.isEmpty else { return nil }
        return item
    }

    private func imageMenu(for plan: ConversionSelection) -> NSMenu? {
        let menu = NSMenu(title: "Image")
        guard addImageTargets(for: plan, to: menu) else { return nil }
        addImageSettings(to: menu)
        return menu
    }

    private func videoMenu(for plan: ConversionSelection) -> NSMenu? {
        let menu = NSMenu(title: "Video")
        if input.ffmpegAvailable, addVideoTargets(for: plan, to: menu) {
            addVideoSettings(to: menu)
        } else {
            menu.addItem(videoUnavailableItem())
        }
        return menu
    }

    @discardableResult
    private func addImageTargets(for plan: ConversionSelection, to menu: NSMenu) -> Bool {
        let targetPlan = plan.imageTargetPlan(
            preferred: ImageFormat(rawValue: input.config.image.format),
            supported: input.imageFormats
        )
        var added = addTargetSections(
            targetPlan,
            to: menu,
            title: { $0.displayName },
            symbol: { $0.systemSymbol },
            action: { .convertImages($0) }
        )
        if let format = targetPlan.sameFormatReencode {
            let isLossy = format.supportsQuality
            menu.addItem(makeItem(
                title: isLossy ? "Compress \(format.displayName)" : "Re-encode \(format.displayName)",
                symbol: isLossy ? "arrow.down.right.and.arrow.up.left" : "arrow.triangle.2.circlepath",
                action: .convertImages(format)
            ))
            added = true
        }
        return added
    }

    @discardableResult
    private func addVideoTargets(for plan: ConversionSelection, to menu: NSMenu) -> Bool {
        let targetPlan = plan.videoTargetPlan(
            preferred: VideoFormat(rawValue: input.config.video.format),
            supported: input.videoFormats
        )
        var added = addTargetSections(
            targetPlan,
            to: menu,
            title: { $0.displayName },
            symbol: { $0.systemSymbol },
            action: { .convertVideos($0) }
        )
        if let format = targetPlan.sameFormatReencode {
            menu.addItem(makeItem(
                title: "Re-encode \(format.displayName)",
                symbol: "arrow.triangle.2.circlepath",
                action: .convertVideos(format)
            ))
            added = true
        }
        return added
    }

    private func addTargetSections<Format: Equatable>(
        _ plan: ConversionTargetPlan<Format>,
        to menu: NSMenu,
        title: (Format) -> String,
        symbol: (Format) -> String,
        action: (Format) -> MenuAction
    ) -> Bool {
        var added = false
        if !plan.recommended.isEmpty {
            menu.addItem(informationalItem("Recommended"))
            for format in plan.recommended {
                menu.addItem(makeItem(title: title(format), symbol: symbol(format), action: action(format)))
                added = true
            }
            if !plan.others.isEmpty {
                menu.addItem(.separator())
            }
        }
        for format in plan.others {
            menu.addItem(makeItem(title: title(format), symbol: symbol(format), action: action(format)))
            added = true
        }
        return added
    }

    private func addImageSettings(to menu: NSMenu) {
        guard input.config.showQualityMenu || input.config.showScaleMenu else { return }
        menu.addItem(.separator())
        if input.config.showQualityMenu {
            menu.addItem(imageQualityItem())
        }
        if input.config.showScaleMenu {
            menu.addItem(imageScaleItem())
        }
    }

    private func addVideoSettings(to menu: NSMenu) {
        guard input.config.showQualityMenu || input.config.showScaleMenu else { return }
        menu.addItem(.separator())
        if input.config.showQualityMenu {
            menu.addItem(videoQualityItem())
        }
        if input.config.showScaleMenu {
            menu.addItem(videoScaleItem())
        }
    }

    private func imageQualityItem() -> NSMenuItem {
        let currentQuality = input.config.image.quality
        let qualityItem = NSMenuItem(
            title: "Quality — \(imageQualityLabel(currentQuality))",
            action: nil,
            keyEquivalent: ""
        )
        qualityItem.image = symbol("slider.horizontal.3")
        let qualityMenu = NSMenu(title: "Quality")
        var matched = false
        for choice in MenuChoices.imageQualities {
            let choiceItem = makeItem(title: choice.title, action: .setImageQuality(choice.value))
            if choice.value == currentQuality {
                choiceItem.state = .on
                matched = true
            }
            qualityMenu.addItem(choiceItem)
        }
        if !matched {
            qualityMenu.addItem(.separator())
            let customItem = makeItem(title: "Custom (\(currentQuality))", action: .setImageQuality(currentQuality))
            customItem.state = .on
            qualityMenu.addItem(customItem)
        }
        qualityItem.submenu = qualityMenu
        return qualityItem
    }

    private func imageScaleItem() -> NSMenuItem {
        let scaleItem = NSMenuItem(
            title: "Scale — \(MenuChoices.scaleLabel(input.config.image.scale))",
            action: nil,
            keyEquivalent: ""
        )
        scaleItem.image = symbol("arrow.up.left.and.arrow.down.right")
        let scaleMenu = NSMenu(title: "Scale")
        for choice in MenuChoices.scales {
            let choiceItem = makeItem(title: choice.title, action: .setImageScale(choice.value))
            if abs(choice.value - input.config.image.scale) < 0.001 { choiceItem.state = .on }
            scaleMenu.addItem(choiceItem)
        }
        scaleItem.submenu = scaleMenu
        return scaleItem
    }

    private func videoQualityItem() -> NSMenuItem {
        let currentQuality = input.config.video.quality
        let qualityItem = NSMenuItem(
            title: "Quality — \(videoQualityLabel(currentQuality))",
            action: nil,
            keyEquivalent: ""
        )
        qualityItem.image = symbol("slider.horizontal.3")
        let qualityMenu = NSMenu(title: "Quality")
        var matched = false
        for choice in MenuChoices.videoQualities {
            let choiceItem = makeItem(title: choice.title, action: .setVideoQuality(choice.value))
            if choice.value == currentQuality {
                choiceItem.state = .on
                matched = true
            }
            qualityMenu.addItem(choiceItem)
        }
        if !matched {
            qualityMenu.addItem(.separator())
            let customItem = makeItem(title: "Custom (CRF \(currentQuality))", action: .setVideoQuality(currentQuality))
            customItem.state = .on
            qualityMenu.addItem(customItem)
        }
        qualityItem.submenu = qualityMenu
        return qualityItem
    }

    private func videoScaleItem() -> NSMenuItem {
        let scaleItem = NSMenuItem(
            title: "Resolution — \(MenuChoices.scaleLabel(input.config.video.scale))",
            action: nil,
            keyEquivalent: ""
        )
        scaleItem.image = symbol("arrow.up.left.and.arrow.down.right")
        let scaleMenu = NSMenu(title: "Resolution")
        for choice in MenuChoices.videoScales {
            let choiceItem = makeItem(title: choice.title, action: .setVideoScale(choice.value))
            if abs(choice.value - input.config.video.scale) < 0.001 { choiceItem.state = .on }
            scaleMenu.addItem(choiceItem)
        }
        scaleItem.submenu = scaleMenu
        return scaleItem
    }

    // MARK: - Terminal

    private func terminalDirectory() -> URL? {
        if input.selection.count == 1, FileKind.detect(input.selection[0]) == .folder {
            return input.selection[0]
        }
        if let first = input.selection.first {
            return first.deletingLastPathComponent()
        }
        if let target = input.target, FileKind.detect(target) == .folder {
            return target
        }
        return nil
    }

    private func terminalItem(directory: URL) -> NSMenuItem {
        let item = NSMenuItem(title: "Open in Terminal", action: nil, keyEquivalent: "")
        item.image = symbol("terminal")
        let submenu = NSMenu(title: "Open in Terminal")
        item.submenu = submenu

        let allowed = Set(input.config.terminalBundleIDs)
        let candidates = input.terminals.filter { allowed.isEmpty || allowed.contains($0.bundleID) }
        let defaultID = input.config.defaultTerminalBundleID ?? candidates.first?.bundleID

        for terminal in candidates {
            let terminalItem = makeItem(
                title: terminal.name,
                symbol: terminal.bundleID == "com.apple.Terminal" ? "apple.terminal" : "terminal",
                action: .openTerminal(terminal.bundleID)
            )
            if terminal.bundleID == defaultID { terminalItem.state = .on }
            submenu.addItem(terminalItem)
        }
        if submenu.items.isEmpty {
            submenu.addItem(makeItem(title: "Terminal", symbol: "terminal", action: .openTerminal("com.apple.Terminal")))
        }
        return item
    }

    // MARK: - Custom actions

    private func addCustomActions(to menu: NSMenu) {
        let visible = input.config.actions.filter { $0.isEnabled && matchesScope($0) }
        guard !visible.isEmpty else { return }
        if !menu.items.isEmpty { menu.addItem(.separator()) }

        if visible.count <= 4 {
            for action in visible {
                menu.addItem(makeItem(title: action.title, symbol: action.symbol, action: .customAction(action.id)))
            }
        } else {
            let item = NSMenuItem(title: "Actions", action: nil, keyEquivalent: "")
            item.image = symbol("bolt.horizontal")
            let submenu = NSMenu(title: "Actions")
            for action in visible {
                submenu.addItem(makeItem(title: action.title, symbol: action.symbol, action: .customAction(action.id)))
            }
            item.submenu = submenu
            menu.addItem(item)
        }
    }

    private func matchesScope(_ action: CustomAction) -> Bool {
        let kinds = input.selection.map(FileKind.detect)
        // With no selected item, Finder's container menu still targets the
        // folder itself, so folder-scoped actions should remain available there.
        if kinds.isEmpty {
            switch action.scope {
            case .any:
                return true
            case .folders:
                guard let target = input.target else { return false }
                return FileKind.detect(target) == .folder
            case .files, .images, .videos:
                return false
            }
        }
        switch action.scope {
        case .any:
            return true
        case .files:
            return !kinds.isEmpty && kinds.allSatisfy { $0 != .folder }
        case .folders:
            return !kinds.isEmpty && kinds.allSatisfy { $0 == .folder }
        case .images:
            return !kinds.isEmpty && kinds.allSatisfy { $0 == .image }
        case .videos:
            return !kinds.isEmpty && kinds.allSatisfy { $0 == .video }
        }
    }

    // MARK: - Helpers

    private func makeItem(title: String, symbol name: String? = nil, action menuAction: MenuAction) -> NSMenuItem {
        actions.append(menuAction)
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        item.tag = actions.count
        if let name { item.image = symbol(name) }
        return item
    }

    private func submenuItem(title: String, symbol name: String, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = symbol(name)
        item.submenu = submenu
        return item
    }

    private func informationalItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func imageUnavailableItem() -> NSMenuItem {
        makeItem(
            title: "No image encoders available — open settings…",
            symbol: "exclamationmark.triangle",
            action: .openSettings
        )
    }

    private func videoUnavailableItem() -> NSMenuItem {
        let title = input.ffmpegAvailable
            ? "No supported video encoders found — open settings…"
            : "Video conversion needs ffmpeg — open settings…"
        return makeItem(
            title: title,
            symbol: "exclamationmark.triangle",
            action: .openSettings
        )
    }

    private func addSkippedItemsNote(to menu: NSMenu, plan: ConversionSelection) {
        guard plan.ignoredCount > 0 else { return }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let noun = plan.ignoredCount == 1 ? "item" : "items"
        menu.addItem(informationalItem("\(plan.ignoredCount) other \(noun) will be skipped"))
    }

    private func symbol(_ name: String) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        // Finder archives the menu before drawing it, which drops the template
        // flag: untinted symbols then appear black on a dark menu. Pinning the
        // brand tint keeps them legible in either appearance.
        let tint = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
            ? NSColor(white: 0.93, alpha: 1)
            : NSColor(white: 0.16, alpha: 1)
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        let image = base.withSymbolConfiguration(config) ?? base
        image.isTemplate = false
        return image
    }

    private func imageQualityLabel(_ value: Int) -> String {
        MenuChoices.imageQualities.first { $0.value == value }?.title ?? "Custom (\(value))"
    }

    private func videoQualityLabel(_ value: Int) -> String {
        MenuChoices.videoQualities.first { $0.value == value }?.title ?? "Custom (CRF \(value))"
    }
}
