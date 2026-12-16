import Foundation

/// Every path the app and its Finder extension need. The extension is
/// sandboxed and can only write inside its container, so the host app mirrors
/// the configuration there and reads the request queue back out.
enum AppPaths {
    static let extensionBundleID = "com.bunon.context.finder"

    static var isExtension: Bool {
        Bundle.main.bundleIdentifier == extensionBundleID
    }

    static var home: URL {
        if let override = ProcessInfo.processInfo.environment["BUNON_CONTEXT_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var supportDirectory: URL {
        if isExtension {
            return sandboxApplicationSupport.appendingPathComponent("Bunon Context", isDirectory: true)
        }
        if let override = ProcessInfo.processInfo.environment["BUNON_CONTEXT_SUPPORT"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Bunon Context", isDirectory: true)
    }

    /// The sandbox container's Application Support folder, as seen from inside
    /// the extension.
    static var sandboxApplicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    /// The extension container's Application Support folder, as seen by the
    /// unsandboxed host app.
    static var extensionSupportDirectory: URL {
        home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent(extensionBundleID, isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
    }

    /// Where the host mirrors the shared config for the sandboxed extension.
    static var mirroredConfigURL: URL {
        extensionSupportDirectory
            .appendingPathComponent("Bunon Context", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }
    static var jobsDirectory: URL { supportDirectory.appendingPathComponent("Jobs", isDirectory: true) }
    static var logsDirectory: URL { supportDirectory.appendingPathComponent("Logs", isDirectory: true) }
    static var actionsLogsDirectory: URL { logsDirectory.appendingPathComponent("Actions", isDirectory: true) }
    static var logURL: URL { logsDirectory.appendingPathComponent("BunonContext.log") }

    static var bundledToolsDirectory: URL? {
        Bundle.main.url(forResource: "Tools", withExtension: nil)
    }

    /// .../BunonContext.app/Contents/PlugIns/BunonFinderSync.appex -> .../BunonContext.app
    static var hostAppBundleURL: URL? {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "appex" {
            return bundleURL
                .deletingLastPathComponent() // PlugIns
                .deletingLastPathComponent() // Contents
                .deletingLastPathComponent() // .app
        }
        if bundleURL.pathExtension == "app" { return bundleURL }
        return nil
    }

    static var hostExecutableURL: URL? {
        guard let app = hostAppBundleURL else { return nil }
        let name = app.deletingPathExtension().lastPathComponent
        let url = app.appendingPathComponent("Contents/MacOS/\(name)")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    static func ensureDirectories() {
        let fm = FileManager.default
        for dir in [supportDirectory, jobsDirectory, logsDirectory, actionsLogsDirectory] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
