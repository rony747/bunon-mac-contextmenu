import AppKit
import Foundation

enum ActionDispatcher {
    static func perform(_ action: MenuAction, selection: [URL], target: URL?) {
        let config = ConfigStore.shared.load()
        switch action {
        case .newFile(let type):
            guard let directory = newFileDirectory(selection: selection, target: target) else {
                Log.error("New file: no destination directory")
                return
            }
            do {
                let url = try NewFileCreator.create(type: type, in: directory)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                Log.error("Could not create \(type.rawValue) file: \(error)")
            }

        case .convertImages(let format):
            startConversion(kind: .image, format: format.rawValue, selection: selection, config: config)

        case .convertVideos(let format):
            startConversion(kind: .video, format: format.rawValue, selection: selection, config: config)

        case .setImageQuality(let value):
            var updated = config
            updated.image.quality = value
            ConfigStore.shared.save(updated)

        case .setImageScale(let value):
            var updated = config
            updated.image.scale = value
            ConfigStore.shared.save(updated)

        case .setVideoQuality(let value):
            var updated = config
            updated.video.quality = value
            ConfigStore.shared.save(updated)

        case .setVideoScale(let value):
            var updated = config
            updated.video.scale = value
            ConfigStore.shared.save(updated)

        case .openTerminal(let bundleID):
            guard let directory = terminalDirectory(selection: selection, target: target),
                  let terminal = TerminalCatalog.resolve(bundleID) else {
                Log.error("Open in Terminal: no terminal or directory")
                return
            }
            terminal.open(directory: directory)

        case .copyPath:
            let paths = selection.isEmpty
                ? (target.map { [$0.path] } ?? [])
                : selection.map { $0.path }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(paths.joined(separator: "\n"), forType: .string)

        case .customAction(let id):
            guard let custom = config.actions.first(where: { $0.id == id }) else { return }
            CustomActionRunner.run(custom, selection: selection, target: target)

        case .openSettings:
            openSettings()
        }
    }

    // MARK: - Conversion

    private static func startConversion(kind: ConversionJob.Kind, format: String, selection: [URL], config: AppConfig) {
        let files: [URL]
        switch kind {
        case .image:
            files = selection.filter { InputTypes.image.contains($0.pathExtension.lowercased()) }
        case .video:
            files = selection.filter { InputTypes.video.contains($0.pathExtension.lowercased()) }
        }
        guard !files.isEmpty else {
            Log.error("Conversion requested but no matching files were selected")
            return
        }

        var imageOptions = config.image
        var videoOptions = config.video
        if kind == .image {
            imageOptions.format = format
        } else {
            videoOptions.format = format
        }

        let job = ConversionJob(
            kind: kind,
            files: files.map { $0.path },
            image: kind == .image ? imageOptions : nil,
            video: kind == .video ? videoOptions : nil,
            outputMode: config.outputMode,
            subfolderName: config.outputSubfolderName,
            customOutputPath: config.customOutputPath,
            revealWhenDone: config.revealAfterConversion,
            notifyWhenDone: config.notificationsEnabled
        )
        JobLauncher.launch(job)
    }

    // MARK: - Directories

    static func newFileDirectory(selection: [URL], target: URL?) -> URL? {
        if selection.count == 1, FileKind.detect(selection[0]) == .folder {
            return selection[0]
        }
        if let target, FileKind.detect(target) == .folder {
            return target
        }
        if let first = selection.first {
            return first.deletingLastPathComponent()
        }
        return target
    }

    static func terminalDirectory(selection: [URL], target: URL?) -> URL? {
        if selection.count == 1, FileKind.detect(selection[0]) == .folder {
            return selection[0]
        }
        if let first = selection.first {
            return first.deletingLastPathComponent()
        }
        if let target, FileKind.detect(target) == .folder {
            return target
        }
        return nil
    }

    // MARK: - Settings

    static func openSettings() {
        if let url = URL(string: "bunoncontext://settings") {
            NSWorkspace.shared.open(url)
            return
        }
        guard let app = AppPaths.hostAppBundleURL else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

enum CustomActionRunner {
    static func run(_ action: CustomAction, selection: [URL], target: URL?) {
        let directory = ActionDispatcher.terminalDirectory(selection: selection, target: target)
            ?? FileManager.default.homeDirectoryForCurrentUser

        switch action.kind {
        case .shell:
            runShell(action.command, selection: selection, directory: directory)
        case .application:
            var arguments = ["-a", action.command]
            arguments.append(contentsOf: selection.map { $0.path })
            run("/usr/bin/open", arguments, workingDirectory: directory, selection: selection)
        case .url:
            let first = selection.first?.path ?? directory.path
            let expanded = action.command
                .replacingOccurrences(of: "{path}", with: encode(first))
                .replacingOccurrences(of: "{dir}", with: encode(directory.path))
            if let url = URL(string: expanded) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private static func runShell(_ command: String, selection: [URL], directory: URL) {
        run("/bin/zsh", ["-lc", command], workingDirectory: directory, selection: selection)
    }

    private static func run(_ executable: String, _ arguments: [String], workingDirectory: URL, selection: [URL]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        var environment = ProcessInfo.processInfo.environment
        environment["BUNON_TARGET_DIR"] = workingDirectory.path
        environment["BUNON_SELECTED_PATHS"] = selection.map { $0.path }.joined(separator: "\n")
        environment["BUNON_FIRST_PATH"] = selection.first?.path ?? workingDirectory.path
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            Log.error("Custom action failed to launch: \(error)")
        }
    }

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}
