import AppKit
import FinderSync
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

private func presentSettingsAlert(title: String, message: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    alert.runModal()
}

// MARK: - Model

final class SettingsModel: ObservableObject {
    @Published var config: AppConfig {
        didSet {
            guard !isLoading else { return }
            // Keep the extension's mirrored copy in sync with host-only facts
            // such as whether ffmpeg is currently available.
            let refreshed = HostCapabilities.refreshed(config, includeTerminals: false)
            ConfigStore.shared.save(refreshed.config)
            if refreshed.changed {
                isLoading = true
                config = refreshed.config
                isLoading = false
            }
        }
    }

    @Published private(set) var refreshToken = 0
    private var isLoading = false
    private var observer: NSObjectProtocol?

    init() {
        config = ConfigStore.shared.load()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.bunon.context.configDidChange"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let disk = ConfigStore.shared.load()
            guard disk != self.config else { return }
            self.isLoading = true
            self.config = disk
            self.isLoading = false
        }
    }

    func refreshHostCapabilities() {
        let refreshed = HostCapabilities.refreshed(config, includeTerminals: true)
        if refreshed.changed {
            isLoading = true
            config = refreshed.config
            isLoading = false
        }
        ConfigStore.shared.save(refreshed.config)
        refreshToken += 1
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }
}

// MARK: - Root

struct SettingsView: View {
    @StateObject private var model = SettingsModel()

    var body: some View {
        TabView {
            GeneralSettingsView(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            ConvertSettingsView(model: model)
                .tabItem { Label("Convert", systemImage: "arrow.triangle.2.circlepath") }
            MenuSettingsView(model: model)
                .tabItem { Label("Menu", systemImage: "list.bullet.rectangle") }
            ActionsSettingsView(model: model)
                .tabItem { Label("Actions", systemImage: "bolt") }
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(minWidth: 660, minHeight: 520)
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var extensionEnabled = FIFinderSyncController.isExtensionEnabled
    @State private var launchAtLogin = false
    @State private var launchAtLoginRequiresApproval = false

    var body: some View {
        Form {
            Section("Finder menu") {
                Toggle("New file menu", isOn: $model.config.showNewMenu)
                Toggle("Convert menu", isOn: $model.config.showConvertMenu)
                Toggle("Open in Terminal menu", isOn: $model.config.showTerminalMenu)
                Toggle("Copy Path", isOn: $model.config.showCopyPath)
                Toggle("Settings item", isOn: $model.config.showSettingsItem)
            }

            Section("After converting") {
                Toggle("Reveal results in Finder", isOn: $model.config.revealAfterConversion)
                Toggle("Show a notification", isOn: $model.config.notificationsEnabled)
                Toggle("Play a sound", isOn: $model.config.playSoundAfterConversion)
                Toggle("Show the progress window for multi-file conversions", isOn: $model.config.showProgressWindow)
            }

            Section("Where converted files go") {
                Picker("Save", selection: $model.config.outputMode) {
                    ForEach(OutputMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if model.config.outputMode == .subfolder {
                    TextField("Subfolder name", text: $model.config.outputSubfolderName)
                }
                if model.config.outputMode == .custom {
                    HStack {
                        TextField("Folder", text: $model.config.customOutputPath)
                        Button("Choose…") { chooseOutputFolder() }
                    }
                }
            }

            Section("Setup Status") {
                extensionStatusRow
                ffmpegStatusRow
                webPStatusRow
                outputStatusRow
                HStack(spacing: 10) {
                    Button("Refresh Status") { refreshStatus() }
                    Button("Conversion Jobs…") {
                        (NSApp.delegate as? AppDelegate)?.showJobs()
                    }
                    Spacer()
                    Button("Open Logs") {
                        NSWorkspace.shared.open(AppPaths.logsDirectory)
                    }
                    Button("Reveal Config") {
                        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.configURL])
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch Bunon Context at login", isOn: launchAtLoginBinding)
                Text("Starts quietly in the menu bar at login without opening this window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if launchAtLoginRequiresApproval {
                    HStack {
                        Text("Approve Bunon Context in System Settings → General → Login Items.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                }
            }

            Section("Settings Backup") {
                HStack(spacing: 12) {
                    Button("Export Settings…") { exportSettings() }
                    Button("Import Settings…") { importSettings() }
                    Spacer()
                }
                Text("Exports preferences and custom actions as a JSON file. Importing replaces the current settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            extensionEnabled = FIFinderSyncController.isExtensionEnabled
            syncLaunchAtLogin()
        }
    }

    private var extensionStatusRow: some View {
        statusRow(
            title: "Finder extension",
            icon: extensionEnabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            tint: extensionEnabled ? .green : .orange,
            detail: extensionEnabled
                ? "Enabled — right-click in Finder to use Bunon Context."
                : "Not enabled yet. Enable it in System Settings → General → Login Items & Extensions → Finder Extensions.",
            buttonTitle: extensionEnabled ? "Settings…" : "Enable…",
            buttonAction: { ExtensionHelper.openExtensionSettings() }
        )
    }

    private var ffmpegStatusRow: some View {
        let ffmpeg = FFmpegLocator.locate(config: model.config)
        return statusRow(
            title: "Video conversion (ffmpeg)",
            icon: ffmpeg == nil ? "xmark.circle.fill" : "checkmark.circle.fill",
            tint: ffmpeg == nil ? .red : .green,
            detail: ffmpeg.map { "Found at \($0.path)" } ?? "Not found — video targets are hidden from Finder.",
            command: ffmpeg == nil ? "brew install ffmpeg" : nil
        )
    }

    private var webPStatusRow: some View {
        let cwebp = ToolLocator.locate("cwebp")
        return statusRow(
            title: "WebP encoding (cwebp)",
            icon: cwebp == nil ? "xmark.circle.fill" : "checkmark.circle.fill",
            tint: cwebp == nil ? .red : .green,
            detail: cwebp.map { "Found at \($0.path)" } ?? "Not found — WebP targets are hidden from Finder.",
            command: cwebp == nil ? "brew install webp" : nil
        )
    }

    private var outputStatusRow: some View {
        let summary = outputLocationSummary
        return statusRow(
            title: "Output location",
            icon: summary.warning ? "exclamationmark.triangle.fill" : "folder",
            tint: summary.warning ? .orange : Color(nsColor: .secondaryLabelColor),
            detail: summary.text
        )
    }

    private var outputLocationSummary: (text: String, warning: Bool) {
        switch model.config.outputMode {
        case .sameFolder:
            return ("Next to each original file.", false)
        case .subfolder:
            let trimmed = model.config.outputSubfolderName.trimmingCharacters(in: .whitespacesAndNewlines)
            return ("In a “\(trimmed.isEmpty ? "Converted" : trimmed)” folder next to each original.", false)
        case .custom:
            let path = (model.config.customOutputPath as NSString).expandingTildeInPath
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if path.isEmpty {
                return ("The fixed folder is empty — files fall back to the original folder.", true)
            }
            return ("In \((path as NSString).abbreviatingWithTildeInPath)", false)
        }
    }

    @ViewBuilder
    private func statusRow(
        title: String,
        icon: String,
        tint: Color,
        detail: String,
        command: String? = nil,
        buttonTitle: String? = nil,
        buttonAction: (() -> Void)? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let command {
                    HStack(spacing: 6) {
                        Text(command)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Button("Copy") {
                            copyToPasteboard(command)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
            }
            Spacer(minLength: 8)
            if let buttonTitle, let buttonAction {
                Button(buttonTitle, action: buttonAction)
            }
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { enabled in updateLaunchAtLogin(enabled) }
        )
    }

    private func syncLaunchAtLogin() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        launchAtLoginRequiresApproval = status == .requiresApproval
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not update the login item"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
        syncLaunchAtLogin()
    }

    private func refreshStatus() {
        extensionEnabled = FIFinderSyncController.isExtensionEnabled
        model.refreshHostCapabilities()
        syncLaunchAtLogin()
    }

    private func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Bunon Context Settings.json"
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var portable = model.config
        // Host-derived facts are recomputed after import on the destination Mac.
        portable.ffmpegAvailable = false
        portable.supportedImageFormats = ImageFormat.allCases.map(\.rawValue)
        portable.supportedVideoFormats = VideoFormat.allCases.map(\.rawValue)
        portable.installedTerminalBundleIDs = []

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(portable).write(to: url, options: .atomic)
        } catch {
            presentSettingsAlert(title: "Could not export settings", message: error.localizedDescription)
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  ["menuTitle", "actions", "image"].contains(where: { object[$0] != nil }) else {
                throw NSError(
                    domain: "com.bunon.context",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "The selected file is not a Bunon Context settings export."]
                )
            }
            let imported = try JSONDecoder().decode(AppConfig.self, from: data)

            let confirmation = NSAlert()
            confirmation.alertStyle = .warning
            confirmation.messageText = "Replace all settings?"
            confirmation.informativeText = "Your current preferences and custom actions will be replaced by the imported file."
            confirmation.addButton(withTitle: "Replace Settings")
            confirmation.addButton(withTitle: "Cancel")
            guard confirmation.runModal() == .alertFirstButtonReturn else { return }

            model.config = imported
            model.refreshHostCapabilities()
        } catch {
            presentSettingsAlert(title: "Could not import settings", message: error.localizedDescription)
        }
    }

    private func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            model.config.customOutputPath = url.path
        }
    }
}

// MARK: - Convert

private struct ConvertSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Image defaults") {
                Picker("Preferred format", selection: $model.config.image.format) {
                    ForEach(ImageFormat.allCases) { format in
                        Text(format.displayName).tag(format.rawValue)
                    }
                }
                SliderRow(title: "Quality", value: $model.config.image.quality, range: 10...100)
                Picker("Scale", selection: $model.config.image.scale) {
                    ForEach(MenuChoices.scales, id: \.value) { choice in
                        Text(choice.title).tag(choice.value)
                    }
                }
                Picker("Rotation", selection: $model.config.image.rotation) {
                    Text("None").tag(0)
                    Text("90°").tag(90)
                    Text("180°").tag(180)
                    Text("270°").tag(270)
                }
                HStack {
                    Text("Maximum size")
                    Spacer()
                    TextField("0", value: $model.config.image.maximumSize, format: .number)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                    Text("px (0 = unlimited)").foregroundStyle(.secondary)
                }
                Toggle("Clamp to a power-of-two size", isOn: $model.config.image.clampPowerOfTwo)
                Text("Applied when you convert from the right-click menu. Your preferred format is listed first when it is available for the selected files; the source format itself is not suggested.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Video defaults") {
                Picker("Preferred format", selection: $model.config.video.format) {
                    ForEach(VideoFormat.allCases) { format in
                        Text(format.displayName).tag(format.rawValue)
                    }
                }
                SliderRow(title: "Quality (CRF)", value: $model.config.video.quality, range: 14...36)
                Picker("Resolution", selection: $model.config.video.scale) {
                    ForEach(MenuChoices.videoScales, id: \.value) { choice in
                        Text(choice.title).tag(choice.value)
                    }
                }
                Picker("Encoder speed", selection: $model.config.video.speed) {
                    ForEach(MenuChoices.encodingSpeeds, id: \.value) { choice in
                        Text(choice.title).tag(choice.value)
                    }
                }
                Toggle("Keep audio", isOn: $model.config.video.keepAudio)
                if model.config.video.keepAudio {
                    HStack {
                        Text("Audio bitrate")
                        Spacer()
                        TextField("160", value: $model.config.video.audioBitrate, format: .number)
                            .frame(width: 70)
                            .multilineTextAlignment(.trailing)
                        Text("kbps").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Text("GIF frame rate")
                    Spacer()
                    Stepper(value: $model.config.video.gifFPS, in: 5...30) {
                        Text("\(model.config.video.gifFPS) fps").monospacedDigit()
                    }
                }
                Text("Your preferred format is listed first when it is available for the selected videos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("ffmpeg") {
                HStack(alignment: .top) {
                    Image(systemName: FFmpegLocator.locate() != nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(FFmpegLocator.locate() != nil ? Color.green : Color.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FFmpegLocator.locate()?.path ?? "Not found")
                            .font(.callout.monospaced())
                        Text("Video conversion needs ffmpeg. Install it with Homebrew: brew install ffmpeg")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    TextField("Custom ffmpeg path", text: $model.config.ffmpegPath)
                    Button("Choose…") { chooseFFmpeg() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFFmpeg() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            model.config.ffmpegPath = url.path
        }
    }
}

// MARK: - Menu

private struct MenuSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var terminals: [TerminalApp] = TerminalCatalog.installed()

    var body: some View {
        Form {
            Section("Menu appearance") {
                TextField("Menu title", text: $model.config.menuTitle)
                Toggle("Show quality submenu in Convert", isOn: $model.config.showQualityMenu)
                Toggle("Show scale / resolution submenu in Convert", isOn: $model.config.showScaleMenu)
            }

            Section("New file types") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    ForEach(NewFileType.allCases) { type in
                        Toggle(isOn: binding(for: type)) {
                            Label(type.displayName, systemImage: type.systemSymbol)
                        }
                    }
                }
            }

            Section("Terminal apps") {
                Toggle("Show every installed terminal", isOn: Binding(
                    get: { model.config.terminalBundleIDs.isEmpty },
                    set: { showAll in
                        model.config.terminalBundleIDs = showAll ? [] : terminals.map { $0.bundleID }
                    }
                ))
                if !model.config.terminalBundleIDs.isEmpty {
                    ForEach(terminals) { terminal in
                        Toggle(isOn: binding(for: terminal)) {
                            Label(terminal.name, systemImage: "terminal")
                        }
                    }
                }
                Picker("Default", selection: $model.config.defaultTerminalBundleID) {
                    Text("First available").tag(String?.none)
                    ForEach(terminals) { terminal in
                        Text(terminal.name).tag(String?.some(terminal.bundleID))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { terminals = TerminalCatalog.installed() }
        .onChange(of: model.refreshToken) { _, _ in
            terminals = TerminalCatalog.installed()
        }
    }

    private func binding(for type: NewFileType) -> Binding<Bool> {
        Binding(
            get: { model.config.enabledNewFileTypes.contains(type.rawValue) },
            set: { enabled in
                var list = model.config.enabledNewFileTypes.filter { $0 != type.rawValue }
                if enabled { list.append(type.rawValue) }
                model.config.enabledNewFileTypes = list
            }
        )
    }

    private func binding(for terminal: TerminalApp) -> Binding<Bool> {
        Binding(
            get: { model.config.terminalBundleIDs.contains(terminal.bundleID) },
            set: { enabled in
                var list = model.config.terminalBundleIDs.filter { $0 != terminal.bundleID }
                if enabled { list.append(terminal.bundleID) }
                model.config.terminalBundleIDs = list
            }
        )
    }
}

// MARK: - Actions

private struct ActionsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var editing: CustomAction?
    @State private var isNew = false

    var body: some View {
        VStack(spacing: 0) {
            if model.config.actions.isEmpty {
                ContentUnavailableView(
                    "No custom actions",
                    systemImage: "bolt.slash",
                    description: Text("Add a shell command, an application or a URL to the Finder menu.")
                )
            } else {
                List {
                    ForEach(Array(model.config.actions.enumerated()), id: \.element.id) { index, action in
                        HStack(spacing: 10) {
                            Image(systemName: action.symbol)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                Text(actionSubtitle(action))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: binding(for: action.id)).labelsHidden()
                            Button {
                                edit(action)
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button("Edit…") { edit(action) }
                            Button("Delete", role: .destructive) { delete(action.id) }
                        }
                    }
                    .onMove { source, destination in
                        model.config.actions.move(fromOffsets: source, toOffset: destination)
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack(spacing: 10) {
                Menu {
                    Button("Shell Command") { add(kind: .shell) }
                    Button("Open Application") { add(kind: .application) }
                    Button("Open URL") { add(kind: .url) }
                } label: {
                    Label("Add Action", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                Text("\(model.config.actions.count) action\(model.config.actions.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Menu {
                    Button("Import Actions…") { importActions() }
                    Button("Export Actions…") { exportActions() }
                        .disabled(model.config.actions.isEmpty)
                    Divider()
                    Button("Open Action Logs") {
                        AppPaths.ensureDirectories()
                        NSWorkspace.shared.open(AppPaths.actionsLogsDirectory)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Import, export or open action logs")
                .accessibilityLabel("Action options")
            }
            .padding(12)
        }
        .sheet(item: $editing) { action in
            ActionEditor(action: action, isNew: isNew) { saved in
                if let index = model.config.actions.firstIndex(where: { $0.id == saved.id }) {
                    model.config.actions[index] = saved
                } else {
                    model.config.actions.append(saved)
                }
                editing = nil
            } onCancel: {
                editing = nil
            }
        }
    }

    private func actionSubtitle(_ action: CustomAction) -> String {
        switch action.kind {
        case .shell: return action.command
        case .application: return "Open with \(action.command)"
        case .url: return action.command
        }
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { model.config.actions.first(where: { $0.id == id })?.isEnabled ?? false },
            set: { enabled in
                if let index = model.config.actions.firstIndex(where: { $0.id == id }) {
                    model.config.actions[index].isEnabled = enabled
                }
            }
        )
    }

    private func add(kind: ActionKind) {
        var action = CustomAction()
        action.kind = kind
        action.title = kind.title
        action.symbol = kind == .shell ? "terminal" : (kind == .application ? "app" : "globe")
        action.command = kind == .application ? "Visual Studio Code" : ""
        isNew = true
        editing = action
    }

    private func edit(_ action: CustomAction) {
        isNew = false
        editing = action
    }

    private func delete(_ id: String) {
        model.config.actions.removeAll { $0.id == id }
    }

    private func importActions() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            var imported = try decodeImportedActions(data)
            guard !imported.isEmpty else {
                throw NSError(
                    domain: "com.bunon.context",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "No custom actions were found in the selected file."]
                )
            }
            for index in imported.indices {
                imported[index].id = UUID().uuidString
            }
            model.config.actions.append(contentsOf: imported)
        } catch {
            presentSettingsAlert(title: "Could not import actions", message: error.localizedDescription)
        }
    }

    private func exportActions() {
        guard !model.config.actions.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Bunon Context Actions.json"
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(model.config.actions).write(to: url, options: .atomic)
        } catch {
            presentSettingsAlert(title: "Could not export actions", message: error.localizedDescription)
        }
    }

    private func decodeImportedActions(_ data: Data) throws -> [CustomAction] {
        if let actions = try? JSONDecoder().decode([CustomAction].self, from: data) {
            return actions
        }
        return try JSONDecoder().decode(AppConfig.self, from: data).actions
    }
}

private struct ActionEditor: View {
    @State var action: CustomAction
    let isNew: Bool
    let onSave: (CustomAction) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Action" : "Edit Action")
                .font(.title2.weight(.semibold))

            Form {
                TextField("Title", text: $action.title)
                Picker("Icon", selection: $action.symbol) {
                    ForEach(CustomAction.symbolChoices, id: \.self) { symbol in
                        Label(CustomAction.symbolTitle(for: symbol), systemImage: symbol).tag(symbol)
                    }
                }
                Picker("Type", selection: $action.kind) {
                    ForEach(ActionKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                Picker("Show for", selection: $action.scope) {
                    ForEach(ActionScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                Toggle("Enabled", isOn: $action.isEnabled)
            }
            .formStyle(.grouped)
            .frame(height: 236)

            switch action.kind {
            case .shell:
                Text("Command")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                TextEditor(text: $action.command)
                    .font(.body.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                    .frame(height: 92)
                Text("Runs in the selected folder. BUNON_TARGET_DIR, BUNON_FIRST_PATH and BUNON_SELECTED_PATHS (newline separated) are available. Output and errors are saved to Action Logs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .application:
                HStack {
                    TextField("Application name or path", text: $action.command)
                    Button("Choose…") { chooseApplication() }
                }
                Text("Choose an app, or enter its name or path. Its output is saved to Action Logs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .url:
                TextField("URL", text: $action.command)
                Text("Use {path} for the first selected item and {dir} for the containing folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { onSave(normalized) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 560, height: 500)
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url {
            action.command = url.path
        }
    }

    private var canSave: Bool {
        !action.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !action.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var normalized: CustomAction {
        var copy = action
        copy.title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.command = copy.command.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }
}

// MARK: - About

private struct AboutSettingsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 88, height: 88)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            Text("Bunon Context")
                .font(.largeTitle.weight(.semibold))
            Text("Image and video conversion, new documents and terminal shortcuts — right from the Finder.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(appVersion).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Menu items")
                    Spacer()
                    Text("\(NewFileType.allCases.count) new file types · \(ImageFormat.allCases.count) image formats · \(VideoFormat.allCases.count) video formats")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
            }
            .padding(14)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 420)

            HStack {
                Button("Open Logs") { NSWorkspace.shared.open(AppPaths.logsDirectory) }
                Button("Reveal Config") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.configURL]) }
            }

            Spacer()
            Text("Inspired by File Converter for Windows. Built natively for macOS.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.7"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "11"
        return "\(version) (\(build))"
    }
}

// MARK: - Controls

private struct SliderRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: Binding(
                    get: { Double(value) },
                    set: { value = Int($0.rounded()) }
                ), in: range)
                Text("\(value)")
                    .monospacedDigit()
                    .frame(width: 32, alignment: .trailing)
            }
        }
    }
}
