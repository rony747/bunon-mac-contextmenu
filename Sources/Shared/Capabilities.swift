import Foundation
import ImageIO

/// What this Mac can actually encode right now. The host detects it and
/// mirrors the result to the Finder extension, which cannot spawn tools or
/// inspect the system.
struct ConversionCapabilities: Equatable {
    let ffmpegAvailable: Bool
    let imageFormats: [ImageFormat]
    let videoFormats: [VideoFormat]

    static func detect(config: AppConfig = ConfigStore.shared.load()) -> ConversionCapabilities {
        let ffmpeg = FFmpegLocator.locate(config: config)
        return ConversionCapabilities(
            ffmpegAvailable: ffmpeg != nil,
            imageFormats: availableImageFormats(),
            videoFormats: ffmpeg.map { availableVideoFormats(for: $0) } ?? []
        )
    }

    static func availableImageFormats() -> [ImageFormat] {
        let cwebpAvailable = ToolLocator.locate("cwebp") != nil
        let writable = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        return ImageFormat.allCases.filter { format in
            switch format {
            case .webp:
                return cwebpAvailable
            case .pdf, .ico:
                // These two are written by our own encoders.
                return true
            default:
                return writable.contains(format.uti)
            }
        }
    }

    static func availableVideoFormats(for ffmpeg: URL) -> [VideoFormat] {
        lock.lock()
        defer { lock.unlock() }
        if let cached = videoFormatCache[ffmpeg.path] {
            return cached
        }
        let formats = probeVideoFormats(for: ffmpeg)
        videoFormatCache[ffmpeg.path] = formats
        return formats
    }

    private static func probeVideoFormats(for ffmpeg: URL) -> [VideoFormat] {
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = ["-hide_banner", "-encoders"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return VideoFormat.allCases
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let output = String(data: data, encoding: .utf8) else {
            // Keep the menu useful if ffmpeg's diagnostic output changes.
            return VideoFormat.allCases
        }

        var encoders = Set<String>()
        for line in output.split(separator: "\n") {
            let columns = line.split(whereSeparator: \.isWhitespace)
            guard columns.count >= 2, columns[0].count == 6 else { continue }
            encoders.insert(String(columns[1]))
        }

        var formats: Set<VideoFormat> = []
        if encoders.contains("libx264") {
            formats.formUnion([.mp4, .mov, .mkv])
        }
        if encoders.contains("libx265") {
            formats.insert(.hevc)
        }
        if encoders.contains("libvpx-vp9") {
            formats.insert(.webm)
        }
        if encoders.contains("gif") {
            formats.insert(.gif)
        }
        if formats.isEmpty {
            // Never blank the menu because of a changed ffmpeg banner.
            return VideoFormat.allCases
        }
        return VideoFormat.allCases.filter { formats.contains($0) }
    }

    private static let lock = NSLock()
    private static var videoFormatCache: [String: [VideoFormat]] = [:]
}
