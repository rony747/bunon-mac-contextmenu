import AppKit
import Foundation

/// A terminal (or editor with an integrated terminal) that can be opened at a
/// folder. Everything is resolved on demand so the menu only lists what is
/// actually installed.
struct TerminalApp: Identifiable, Equatable {
    enum LaunchStyle: Equatable {
        case openApp
        case executable(URL, [String])
    }

    let bundleID: String
    let name: String
    let appURL: URL
    let style: LaunchStyle

    var id: String { bundleID }

    static func == (lhs: TerminalApp, rhs: TerminalApp) -> Bool {
        lhs.bundleID == rhs.bundleID && lhs.appURL == rhs.appURL
    }

    func open(directory: URL) {
        switch style {
        case .openApp:
            run("/usr/bin/open", ["-a", appURL.path, directory.path])
        case .executable(let executable, let arguments):
            run(executable.path, arguments.map { $0.replacingOccurrences(of: "{dir}", with: directory.path) })
        }
    }

    private func run(_ executable: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        do {
            try process.run()
        } catch {
            Log.error("Failed to launch \(name): \(error)")
        }
    }
}

/// Menu-facing description of a terminal. The sandboxed Finder extension only
/// needs the identifier and the name; launching happens in the host app.
struct TerminalDescriptor: Identifiable, Equatable {
    let bundleID: String
    let name: String

    var id: String { bundleID }
}

enum TerminalCatalog {
    private struct Definition {
        let bundleID: String
        let name: String
        let style: (URL) -> TerminalApp.LaunchStyle
    }

    private static let definitions: [Definition] = [
        Definition(bundleID: "com.apple.Terminal", name: "Terminal") { _ in .openApp },
        Definition(bundleID: "com.googlecode.iterm2", name: "iTerm2") { _ in .openApp },
        Definition(bundleID: "dev.warp.Warp-Stable", name: "Warp") { _ in .openApp },
        Definition(bundleID: "com.mitchellh.ghostty", name: "Ghostty") { app in
            .executable(app.appendingPathComponent("Contents/MacOS/ghostty"), ["--working-directory={dir}"])
        },
        Definition(bundleID: "com.microsoft.VSCode", name: "Visual Studio Code") { _ in .openApp },
        Definition(bundleID: "com.github.wez.wezterm", name: "WezTerm") { app in
            .executable(app.appendingPathComponent("Contents/MacOS/wezterm"), ["start", "--cwd", "{dir}"])
        },
        Definition(bundleID: "net.kovidgoyal.kitty", name: "kitty") { app in
            .executable(app.appendingPathComponent("Contents/MacOS/kitty"), ["--directory", "{dir}"])
        },
        Definition(bundleID: "org.alacritty", name: "Alacritty") { app in
            .executable(app.appendingPathComponent("Contents/MacOS/alacritty"), ["--working-directory", "{dir}"])
        }
    ]

    /// All installed terminal apps in catalog order. Terminal is always present.
    static func installed() -> [TerminalApp] {
        var result: [TerminalApp] = []
        for definition in definitions {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: definition.bundleID) else {
                continue
            }
            let style = definition.style(url)
            if case .executable(let executable, _) = style,
               !FileManager.default.isExecutableFile(atPath: executable.path) {
                continue
            }
            result.append(TerminalApp(
                bundleID: definition.bundleID,
                name: definition.name,
                appURL: url,
                style: style
            ))
        }
        return result
    }

    /// Every known terminal, without asking LaunchServices whether it is
    /// installed. Used by the sandboxed extension, which cannot enumerate apps.
    static func descriptors(for bundleIDs: [String]) -> [TerminalDescriptor] {
        let wanted = Set(bundleIDs)
        // Keep the catalog order, not the order stored in the config.
        return definitions
            .filter { wanted.contains($0.bundleID) }
            .map { TerminalDescriptor(bundleID: $0.bundleID, name: $0.name) }
    }

    /// Installed terminals as plain descriptors (host app only).
    static func installedDescriptors() -> [TerminalDescriptor] {
        installed().map { TerminalDescriptor(bundleID: $0.bundleID, name: $0.name) }
    }

    static func resolve(_ bundleID: String?) -> TerminalApp? {
        let all = installed()
        if let bundleID, let match = all.first(where: { $0.bundleID == bundleID }) {
            return match
        }
        return all.first
    }
}