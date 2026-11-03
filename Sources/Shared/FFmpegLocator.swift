import Foundation

enum FFmpegLocator {
    private static var cached: URL?
    /// The custom path the cache was built for; changing it invalidates the cache.
    private static var cachedExplicitPath: String?

    static func locate(config: AppConfig = ConfigStore.shared.load()) -> URL? {
        let explicit = config.ffmpegPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if cachedExplicitPath != explicit {
            cachedExplicitPath = explicit
            cached = nil
        }

        if !explicit.isEmpty {
            let expanded = (explicit as NSString).expandingTildeInPath
            if FileManager.default.isExecutableFile(atPath: expanded) {
                let url = URL(fileURLWithPath: expanded)
                cached = url
                return url
            }
        }

        if let cached, FileManager.default.isExecutableFile(atPath: cached.path) {
            return cached
        }

        var candidates: [String] = []
        if !explicit.isEmpty { candidates.append((explicit as NSString).expandingTildeInPath) }
        if let bundled = AppPaths.bundledToolsDirectory {
            candidates.append(bundled.appendingPathComponent("ffmpeg").path)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/opt/local/bin/ffmpeg",
            AppPaths.home.appendingPathComponent("bin/ffmpeg").path
        ])
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                candidates.append(String(directory) + "/ffmpeg")
            }
        }

        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            cached = URL(fileURLWithPath: candidate)
            return cached
        }
        return nil
    }

    static func ffprobe(for ffmpeg: URL) -> URL? {
        let sibling = ffmpeg.deletingLastPathComponent().appendingPathComponent("ffprobe")
        if FileManager.default.isExecutableFile(atPath: sibling.path) { return sibling }
        if let bundled = AppPaths.bundledToolsDirectory {
            let url = bundled.appendingPathComponent("ffprobe")
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }
}

/// Generic helper for small bundled command line tools (cwebp, ffmpeg, ...).
enum ToolLocator {
    static func locate(_ name: String, extraCandidates: [String] = []) -> URL? {
        var candidates = extraCandidates
        if let bundled = AppPaths.bundledToolsDirectory {
            candidates.append(bundled.appendingPathComponent(name).path)
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/opt/local/bin/\(name)",
            AppPaths.home.appendingPathComponent("bin/\(name)").path
        ])
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                candidates.append(String(directory) + "/\(name)")
            }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
}