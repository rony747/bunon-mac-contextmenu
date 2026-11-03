import Foundation
import os

enum Log {
    private static let logger = Logger(subsystem: "com.bunon.context", category: "app")
    private static let queue = DispatchQueue(label: "com.bunon.context.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func info(_ message: String) {
        write("INFO", message)
        logger.info("\(message, privacy: .public)")
    }

    static func error(_ message: String) {
        write("ERROR", message)
        logger.error("\(message, privacy: .public)")
    }

    private static func write(_ level: String, _ message: String) {
        // The conversion runner and other CLI entry points call exit() as soon
        // as the work is done, which would drop asynchronously queued lines.
        queue.sync {
            AppPaths.ensureDirectories()
            let line = "[\(formatter.string(from: Date()))] [\(level)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            let url = AppPaths.logURL
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
            rotateIfNeeded()
        }
    }

    private static func rotateIfNeeded() {
        let fm = FileManager.default
        guard let size = try? fm.attributesOfItem(atPath: AppPaths.logURL.path)[.size] as? NSNumber,
              size.intValue > 2_000_000 else { return }
        let old = AppPaths.logsDirectory.appendingPathComponent("BunonContext.old.log")
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: AppPaths.logURL, to: old)
    }
}
