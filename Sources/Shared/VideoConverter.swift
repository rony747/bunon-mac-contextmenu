import Foundation
import Dispatch

enum VideoConverter {
    static func convert(
        source: URL,
        to destination: URL,
        format: VideoFormat,
        options: VideoOptions,
        progress: ((Double) -> Void)? = nil,
        isCancelled: @escaping () -> Bool = { false }
    ) throws {
        if isCancelled() {
            throw ConversionError.cancelled
        }
        guard let ffmpeg = FFmpegLocator.locate() else {
            throw ConversionError.ffmpegMissing
        }

        let arguments = try arguments(
            source: source,
            destination: destination,
            format: format,
            options: options
        )

        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = arguments

        let errorURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("bunon-ffmpeg-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errorURL) }
        let errorHandle = try FileHandle(forWritingTo: errorURL)
        process.standardError = errorHandle
        process.standardInput = FileHandle.nullDevice

        let outputPipe = Pipe()
        process.standardOutput = outputPipe

        let duration = probeDuration(source: source, ffprobe: FFmpegLocator.ffprobe(for: ffmpeg))

        let progressQueue = DispatchQueue(label: "com.bunon.context.ffmpeg-progress")
        var buffer = ""
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            progressQueue.sync {
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: "\n") {
                    let line = String(buffer[..<newline])
                    buffer = String(buffer[buffer.index(after: newline)...])
                    if line.hasPrefix("out_time_ms="), duration > 0,
                       let microseconds = Double(line.dropFirst("out_time_ms=".count)) {
                        let seconds = microseconds / 1_000_000.0
                        progress?(min(1.0, max(0.0, seconds / duration)))
                    }
                }
            }
        }

        do {
            try process.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            throw ConversionError.ffmpegFailed(error.localizedDescription)
        }

        let cancelledByMonitor = CancellationFlag()
        let monitorQueue = DispatchQueue(label: "com.bunon.context.ffmpeg-cancel")
        let cancelTimer = DispatchSource.makeTimerSource(queue: monitorQueue)
        cancelTimer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        cancelTimer.setEventHandler {
            guard !cancelledByMonitor.isSet, isCancelled() else { return }
            cancelledByMonitor.set()
            process.terminate()
        }
        cancelTimer.resume()

        process.waitUntilExit()
        cancelTimer.cancel()
        outputPipe.fileHandleForReading.readabilityHandler = nil
        try? errorHandle.close()

        if cancelledByMonitor.isSet || (isCancelled() && process.terminationStatus != 0) {
            try? FileManager.default.removeItem(at: destination)
            throw ConversionError.cancelled
        }

        let errorText = (try? String(contentsOf: errorURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard process.terminationStatus == 0 else {
            let detail = errorText.isEmpty ? "ffmpeg exited with code \(process.terminationStatus)." : errorText
            throw ConversionError.ffmpegFailed(detail)
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw ConversionError.ffmpegFailed("ffmpeg produced an empty file.")
        }
        progress?(1.0)
    }

    // MARK: - Command line

    static func arguments(
        source: URL,
        destination: URL,
        format: VideoFormat,
        options: VideoOptions
    ) throws -> [String] {
        var arguments = ["-hide_banner", "-nostdin", "-progress", "pipe:1", "-loglevel", "error", "-y", "-i", source.path]

        // Config files can hold values the UI would never produce; keep ffmpeg
        // inside its supported range instead of failing the whole conversion.
        let quality = min(max(options.quality, 0), 51)
        let speed = MenuChoices.encodingSpeeds.contains { $0.value == options.speed } ? options.speed : "medium"
        let audioBitrate = min(max(options.audioBitrate, 8), 512)

        let videoFilter = makeVideoFilter(format: format, options: options)
        if !videoFilter.isEmpty {
            arguments += ["-vf", videoFilter]
        }

        switch format {
        case .mp4, .mov, .mkv:
            arguments += [
                "-c:v", "libx264",
                "-preset", speed,
                "-crf", String(quality),
                "-pix_fmt", "yuv420p"
            ]
            if format != .mkv {
                arguments += ["-movflags", "+faststart"]
            }
        case .hevc:
            arguments += [
                "-c:v", "libx265",
                "-preset", speed,
                "-crf", String(quality),
                "-pix_fmt", "yuv420p",
                "-tag:v", "hvc1",
                "-movflags", "+faststart"
            ]
        case .webm:
            arguments += [
                "-c:v", "libvpx-vp9",
                "-crf", String(quality),
                "-b:v", "0",
                "-row-mt", "1",
                "-deadline", "good",
                "-cpu-used", "2"
            ]
        case .gif:
            arguments += ["-an", "-loop", "0"]
        }

        if format == .gif {
            // Palette generation happens inside the single -vf expression above.
        } else if options.keepAudio {
            switch format {
            case .webm:
                arguments += ["-c:a", "libopus", "-b:a", "\(audioBitrate)k"]
            default:
                arguments += ["-c:a", "aac", "-b:a", "\(audioBitrate)k"]
            }
        } else {
            arguments += ["-an"]
        }

        if format == .mkv {
            arguments += ["-f", "matroska"]
        }

        arguments.append(destination.path)
        return arguments
    }

    static func makeVideoFilter(format: VideoFormat, options: VideoOptions) -> String {
        var filters: [String] = []

        let rotation = ImageConverter.normalizedRotation(options.rotation)
        if rotation == 90 {
            filters.append("transpose=1")
        } else if rotation == 180 {
            filters.append("hflip")
            filters.append("vflip")
        } else if rotation == 270 {
            filters.append("transpose=2")
        }

        let scale = min(max(options.scale, 0.01), 10.0)
        if abs(scale - 1.0) > 0.001 {
            if format == .gif {
                filters.append("scale=trunc(iw*\(scale)):-2:flags=lanczos")
            } else {
                filters.append("scale=trunc(iw*\(scale)/2)*2:trunc(ih*\(scale)/2)*2")
            }
        }

        if format == .gif {
            filters.append("fps=\(min(max(1, options.gifFPS), 60))")
            let chain = filters.isEmpty ? "" : filters.joined(separator: ",") + ","
            return chain + "split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5"
        }

        if !filters.isEmpty {
            filters.append("format=yuv420p")
        }
        return filters.joined(separator: ",")
    }

    static func probeDuration(source: URL, ffprobe: URL?) -> Double {
        guard let ffprobe else { return 0 }
        let process = Process()
        process.executableURL = ffprobe
        process.arguments = [
            "-v", "error",
            "-show_entries", "format=duration",
            "-of", "default=noprint_wrappers=1:nokey=1",
            source.path
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return 0
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return 0 }
        return Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
}

private final class CancellationFlag {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
