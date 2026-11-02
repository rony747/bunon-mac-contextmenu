import AppKit
import Foundation

/// A menu command captured in the Finder extension and handed to the host app.
/// The extension is sandboxed, so it cannot touch the file system outside its
/// own container; the host app performs the actual work.
struct ContextRequest: Codable {
    var action: MenuAction
    var selection: [String]
    var target: String?
}

enum RequestBroker {
    static let scheme = "bunoncontext"
    static let extensionBundleID = "com.bunon.context.finder"

    /// Where the sandboxed extension drops queued requests. Both processes
    /// resolve the same location: the extension through its container, the
    /// host app through the absolute container path.
    static var requestsDirectory: URL {
        if AppPaths.isExtension {
            return FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Requests", isDirectory: true)
        }
        return AppPaths.extensionSupportDirectory
            .appendingPathComponent("Requests", isDirectory: true)
    }

    @discardableResult
    static func submit(_ request: ContextRequest) -> URL? {
        do {
            try FileManager.default.createDirectory(at: requestsDirectory, withIntermediateDirectories: true)
            let id = UUID().uuidString
            let fileURL = requestsDirectory.appendingPathComponent("\(id).json")
            let data = try JSONEncoder().encode(request)
            try data.write(to: fileURL, options: .atomic)

            var components = URLComponents()
            components.scheme = scheme
            components.host = "request"
            components.queryItems = [URLQueryItem(name: "id", value: id)]
            return components.url
        } catch {
            Log.error("Could not queue request: \(error)")
            return nil
        }
    }

    static func consumeRequest(id: String) -> ContextRequest? {
        guard id.rangeOfCharacter(from: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted) == nil else {
            Log.error("Rejected malformed request id")
            return nil
        }
        let fileURL = requestsDirectory.appendingPathComponent("\(id).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        guard let data = try? Data(contentsOf: fileURL) else {
            Log.error("Missing request \(id)")
            return nil
        }
        do {
            return try JSONDecoder().decode(ContextRequest.self, from: data)
        } catch {
            Log.error("Could not decode request: \(error)")
            return nil
        }
    }

    static func cleanupStaleRequests() {
        guard !AppPaths.isExtension else { return }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: requestsDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return
        }
        let cutoff = Date().addingTimeInterval(-3600)
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if date < cutoff { try? fm.removeItem(at: file) }
        }
    }
}
