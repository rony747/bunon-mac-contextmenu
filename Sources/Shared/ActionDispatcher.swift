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
                Notifier.post(
                    title: "Could not create \(type.displayName)",
                    body: error.localizedDescription
                )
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
        let plan = ConversionSelection(selection: selection)
        let files: [URL]
        switch kind {
        case .image:
            files = plan.images
        case .video:
            files = plan.videos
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
            notifyWhenDone: config.notificationsEnabled,
            playSound: config.playSoundAfterConversion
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
            runLogged(
                "/bin/zsh",
                ["-lc", action.command],
                workingDirectory: directory,
                selection: selection,
                action: action
            )
        case .application:
            var arguments = ["-a", action.command]
            arguments.append(contentsOf: selection.map { $0.path })
            runLogged(
                "/usr/bin/open",
                arguments,
                workingDirectory: directory,
                selection: selection,
                action: action
            )
        case .url:
            let first = selection.first?.path ?? directory.path
            let expanded = action.command
                .replacingOccurrences(of: "{path}", with: encode(first))
                .replacingOccurrences(of: "{dir}", with: encode(directory.path))
            guard let url = URL(string: expanded) else {
                Log.error("Custom action \(action.title) has an invalid URL: \(expanded)")
                Notifier.post(title: "Action failed", body: "\(action.title) has an invalid URL.")
                return
            }
            if !NSWorkspace.shared.open(url) {
                Log.error("Custom action \(action.title) could not open \(expanded)")
                Notifier.post(title: "Action failed", body: "\(action.title) could not open its URL.")
            }
        }
    }

    private static func runLogged(
        _ executable: String,
        _ arguments: [String],
        workingDirectory: URL,
        selection: [URL],
        action: CustomAction
    ) {
        let logURL = makeLogURL(for: action)
        let logHandle: FileHandle?
        do {
            AppPaths.ensureDirectories()
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: logURL)
            try handle.write(contentsOf: invocationLog(
                executable: executable,
                arguments: arguments,
                workingDirectory: workingDirectory,
                selection: selection,
                action: action
            ))
            logHandle = handle
            Log.info("Custom action \(action.title) log: \(logURL.path)")
        } catch {
            logHandle = nil
            Log.error("Could not create log for action \(action.title): \(error)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory

        var environment = ProcessInfo.processInfo.environment
        environment["BUNON_TARGET_DIR"] = workingDirectory.path
        environment["BUNON_SELECTED_PATHS"] = selection.map { $0.path }.joined(separator: "\n")
        environment["BUNON_FIRST_PATH"] = selection.first?.path ?? workingDirectory.path
        process.environment = environment
        process.standardOutput = logHandle ?? FileHandle.nullDevice
        process.standardError = logHandle ?? FileHandle.nullDevice

        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            if let logHandle {
                let footer = "\n[\(timestamp())] [exit \(status)]\n"
                try? logHandle.write(contentsOf: Data(footer.utf8))
                try? logHandle.close()
            }
            guard status != 0 else { return }
            Log.error("Custom action \(action.title) exited with status \(status)")
            var body = "\(action.title) exited with status \(status)."
            if let output = failureOutput(from: logURL) {
                body += " \(output)"
            }
            Notifier.post(title: "Action failed", body: body)
        }

        do {
            try process.run()
        } catch {
            if let logHandle { try? logHandle.close() }
            Log.error("Custom action failed to launch: \(error)")
            Notifier.post(
                title: "Action failed",
                body: "\(action.title) could not be started: \(error.localizedDescription)"
            )
        }
    }

    private static func invocationLog(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        selection: [URL],
        action: CustomAction
    ) -> Data {
        var lines: [String] = []
        lines.append("[\(timestamp())] \(action.title)")
        lines.append("Kind: \(action.kind.title)")
        lines.append("Executable: \(executable)")
        if !arguments.isEmpty {
            lines.append("Arguments: \(arguments.joined(separator: " "))")
        }
        lines.append("Working directory: \(workingDirectory.path)")
        lines.append("Selected paths:")
        if selection.isEmpty {
            lines.append("  (none)")
        } else {
            lines.append(contentsOf: selection.map { "  \($0.path)" })
        }
        lines.append("--- output ---")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private static func makeLogURL(for action: CustomAction) -> URL {
        let safeTitle = String(action.title.map { $0.isLetter || $0.isNumber ? $0 : "-" })
            .prefix(40)
        let name = safeTitle.isEmpty ? "action" : String(safeTitle)
        let stamp = Int(Date().timeIntervalSince1970)
        let token = String(UUID().uuidString.prefix(4))
        return AppPaths.actionsLogsDirectory.appendingPathComponent("\(stamp)-\(name)-\(token).log")
    }

    private static func failureOutput(from logURL: URL) -> String? {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8),
              let marker = text.range(of: "--- output ---") else {
            return nil
        }
        let lines = text[marker.upperBound...]
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("[exit ") }
        guard !lines.isEmpty else { return nil }
        let summary = lines.suffix(3).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summary.isEmpty else { return nil }
        return summary.count > 240 ? "…" + summary.suffix(239) : summary
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func encode(_ value: String) -> String {
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
        // .urlPathAllowed leaves query and fragment delimiters intact, which
        // would truncate a file name that contains them.
        return encoded
            .replacingOccurrences(of: "?", with: "%3F")
            .replacingOccurrences(of: "#", with: "%23")
    }
}
