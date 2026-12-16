import AppKit
import Foundation
import UserNotifications

struct ConversionJob: Codable {
    enum Kind: String, Codable {
        case image
        case video
    }

    var id: String = UUID().uuidString
    var kind: Kind
    var files: [String]
    var image: ImageOptions?
    var video: VideoOptions?
    var outputMode: OutputMode = .sameFolder
    var subfolderName: String = "Converted"
    var customOutputPath: String = ""
    var revealWhenDone: Bool = true
    var notifyWhenDone: Bool = true
    /// Optional so jobs queued by an older build still decode.
    var playSound: Bool? = nil
    var createdAt: Date = Date()

    init(
        id: String = UUID().uuidString,
        kind: Kind,
        files: [String],
        image: ImageOptions? = nil,
        video: VideoOptions? = nil,
        outputMode: OutputMode = .sameFolder,
        subfolderName: String = "Converted",
        customOutputPath: String = "",
        revealWhenDone: Bool = true,
        notifyWhenDone: Bool = true,
        playSound: Bool? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.files = files
        self.image = image
        self.video = video
        self.outputMode = outputMode
        self.subfolderName = subfolderName
        self.customOutputPath = customOutputPath
        self.revealWhenDone = revealWhenDone
        self.notifyWhenDone = notifyWhenDone
        self.playSound = playSound
        self.createdAt = createdAt
    }

    /// Queued jobs are written by whichever build spawned them, so keep
    /// decoding tolerant of missing optional bookkeeping fields.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        kind = try c.decode(Kind.self, forKey: .kind)
        files = try c.decode([String].self, forKey: .files)
        image = try? c.decodeIfPresent(ImageOptions.self, forKey: .image)
        video = try? c.decodeIfPresent(VideoOptions.self, forKey: .video)
        if let v = try? c.decode(OutputMode.self, forKey: .outputMode) { outputMode = v }
        if let v = try? c.decode(String.self, forKey: .subfolderName) { subfolderName = v }
        if let v = try? c.decode(String.self, forKey: .customOutputPath) { customOutputPath = v }
        if let v = try? c.decode(Bool.self, forKey: .revealWhenDone) { revealWhenDone = v }
        if let v = try? c.decode(Bool.self, forKey: .notifyWhenDone) { notifyWhenDone = v }
        if let v = try? c.decode(Bool.self, forKey: .playSound) { playSound = v }
        if let v = try? c.decode(Date.self, forKey: .createdAt) { createdAt = v }
    }
}

struct JobReport {
    var outputs: [URL] = []
    var failures: [(file: String, message: String)] = []
    var cancelled = false

    var succeeded: Int { outputs.count }
    var failed: Int { failures.count }
    var isFullSuccess: Bool { failures.isEmpty && !outputs.isEmpty && !cancelled }
}

enum ConversionJobRunner {
    @discardableResult
    static func run(job: ConversionJob) -> JobReport {
        var report = JobReport()
        let reporter = JobStatusReporter(job: job)
        let cancellation = JobCancellation(jobID: job.id)
        var wasCancelled = false
        Log.info("Job \(job.id) started: \(job.kind.rawValue), \(job.files.count) file(s)")

        for path in job.files {
            if cancellation.isCancellationRequested {
                wasCancelled = true
                break
            }
            let source = URL(fileURLWithPath: path)
            reporter.beginFile(path)
            do {
                let destination = try destinationURL(for: source, job: job)
                switch job.kind {
                case .image:
                    guard let options = job.image,
                          let format = ImageFormat(rawValue: options.format) else {
                        throw ConversionError.unsupportedFormat("image format")
                    }
                    try ImageConverter.convert(source: source, to: destination, format: format, options: options)
                case .video:
                    guard let options = job.video,
                          let format = VideoFormat(rawValue: options.format) else {
                        throw ConversionError.unsupportedFormat("video format")
                    }
                    try VideoConverter.convert(
                        source: source,
                        to: destination,
                        format: format,
                        options: options,
                        progress: { reporter.setProgress($0) },
                        isCancelled: { cancellation.isCancellationRequested }
                    )
                }
                report.outputs.append(destination)
                reporter.completeFile(destination)
                Log.info("Converted \(source.lastPathComponent) -> \(destination.path)")
            } catch {
                if let conversionError = error as? ConversionError,
                   case .cancelled = conversionError {
                    wasCancelled = true
                    break
                }
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                report.failures.append((source.lastPathComponent, message))
                reporter.failFile(source.lastPathComponent, message: message)
                Log.error("Failed to convert \(source.path): \(message)")
            }
        }

        cancellation.finish()
        if wasCancelled {
            report.cancelled = true
            reporter.finish(state: .cancelled)
            Log.info("Job \(job.id) cancelled: \(report.succeeded) succeeded, \(report.failed) failed")
            return report
        }

        reporter.finish(state: report.failures.isEmpty ? .completed : .failed)
        if job.notifyWhenDone || job.playSound == true {
            Notifier.report(job: job, report: report, notify: job.notifyWhenDone)
        }
        if job.revealWhenDone, !report.outputs.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(report.outputs)
        }
        Log.info("Job \(job.id) finished: \(report.succeeded) succeeded, \(report.failed) failed")
        return report
    }

    static func destinationURL(for source: URL, job: ConversionJob) throws -> URL {
        let directory: URL
        switch job.outputMode {
        case .sameFolder:
            directory = source.deletingLastPathComponent()
        case .subfolder:
            let name = job.subfolderName.trimmingCharacters(in: .whitespacesAndNewlines)
            directory = source.deletingLastPathComponent()
                .appendingPathComponent(name.isEmpty ? "Converted" : name, isDirectory: true)
        case .custom:
            let path = (job.customOutputPath as NSString).expandingTildeInPath
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // An empty setting would otherwise resolve to the current
            // directory; fall back to the source folder instead.
            directory = path.isEmpty
                ? source.deletingLastPathComponent()
                : URL(fileURLWithPath: path, isDirectory: true)
        }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw ConversionError.writeFailed(
                "Could not create \(directory.path). Choose another output folder in Bunon Context Settings."
            )
        }

        let fileExtension: String
        switch job.kind {
        case .image:
            let format = ImageFormat(rawValue: job.image?.format ?? "") ?? .jpeg
            fileExtension = format.fileExtension
        case .video:
            let format = VideoFormat(rawValue: job.video?.format ?? "") ?? .mp4
            fileExtension = format.fileExtension
        }

        var base = source.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent("\(base).\(fileExtension)")
        if candidate.standardizedFileURL == source.standardizedFileURL {
            base += " converted"
            candidate = directory.appendingPathComponent("\(base).\(fileExtension)")
        }
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(index).\(fileExtension)")
            index += 1
        }
        return candidate
    }
}

enum JobLauncher {
    /// Hands the job to a short lived copy of the app binary so the conversion
    /// keeps running even if Finder unloads the extension.
    static func launch(_ job: ConversionJob) {
        AppPaths.ensureDirectories()
        let jobURL = AppPaths.jobsDirectory.appendingPathComponent("\(job.id).json")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(job).write(to: jobURL, options: .atomic)
        } catch {
            Log.error("Could not write job file: \(error)")
            ConversionJobRunner.run(job: job)
            return
        }

        guard let executable = AppPaths.hostExecutableURL else {
            Log.error("Host executable not found; running job inside the extension process.")
            ConversionJobRunner.run(job: job)
            return
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["--run-job", jobURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // Publish the job immediately so the host can open a progress window
        // before the child has finished stamping its own first status.
        _ = JobStatusReporter(job: job)
        do {
            try process.run()
            Log.info("Spawned conversion process \(process.processIdentifier) for job \(job.id)")
            DistributedNotificationCenter.default().postNotificationName(
                JobNotifications.didStart,
                object: job.id,
                userInfo: ["fileCount": job.files.count],
                deliverImmediately: true
            )
        } catch {
            Log.error("Could not spawn conversion process: \(error)")
            ConversionJobRunner.run(job: job)
        }
    }
}

enum Notifier {
    private static var didRequestAuthorization = false

    static func requestAuthorizationIfNeeded() {
        guard !didRequestAuthorization else { return }
        didRequestAuthorization = true
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                Log.error("Notification authorization failed: \(error)")
            } else {
                Log.info("Notification authorization granted: \(granted)")
            }
        }
    }

    static func report(job: ConversionJob, report: JobReport, notify: Bool) {
        let title: String
        let body: String
        let sound = job.playSound == true

        if report.isFullSuccess {
            let formatName: String
            switch job.kind {
            case .image:
                formatName = (ImageFormat(rawValue: job.image?.format ?? "") ?? .jpeg).displayName
            case .video:
                formatName = (VideoFormat(rawValue: job.video?.format ?? "") ?? .mp4).displayName
            }
            title = report.succeeded == 1 ? "Converted to \(formatName)" : "Converted \(report.succeeded) files to \(formatName)"
            body = report.outputs.count == 1
                ? report.outputs[0].lastPathComponent
                : "Saved \(destinationSummary(for: job))."
        } else if report.failed == 0 {
            return
        } else if report.succeeded > 0 {
            let total = report.succeeded + report.failed
            title = "Converted \(report.succeeded) of \(total) files"
            body = failureSummary(report: report)
        } else {
            title = "Conversion failed"
            body = failureSummary(report: report)
        }

        if sound {
            playCompletionSound()
        }
        if notify {
            // The sound is played locally instead so that the preference also
            // works when banners are turned off or notifications are denied.
            post(title: title, body: body, sound: false)
        }
    }

    private static func destinationSummary(for job: ConversionJob) -> String {
        switch job.outputMode {
        case .sameFolder:
            return "next to the originals"
        case .subfolder:
            let name = job.subfolderName.trimmingCharacters(in: .whitespacesAndNewlines)
            return "in the “\(name.isEmpty ? "Converted" : name)” folder"
        case .custom:
            let path = (job.customOutputPath as NSString).expandingTildeInPath
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? "next to the originals" : "in \(path)"
        }
    }

    private static func failureSummary(report: JobReport) -> String {
        guard let first = report.failures.first else {
            return "The conversion could not be completed."
        }
        let file = URL(fileURLWithPath: first.file).lastPathComponent
        let message = first.message.count > 180
            ? String(first.message.prefix(177)) + "…"
            : first.message
        let prefix = report.failed > 1 ? "\(report.failed) files failed. " : ""
        let terminator = message.hasSuffix(".") || message.hasSuffix("!") || message.hasSuffix("?") ? " " : ". "
        return "\(prefix)\(file): \(message)\(terminator)Open Conversion Jobs for details."
    }

    /// The sound preference is independent of notifications: turning banners
    /// off should not silently disable the completion sound as well. The
    /// short lived conversion process exits immediately, so play the system
    /// sound through afplay instead of an in-process NSSound.
    private static func playCompletionSound() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        process.arguments = ["/System/Library/Sounds/Glass.aiff"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            Log.info("Playing completion sound")
        } catch {
            NSSound.beep()
        }
    }

    static func post(title: String, body: String, sound: Bool = false) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound { content.sound = .default }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let semaphore = DispatchSemaphore(value: 0)
        UNUserNotificationCenter.current().add(request) { error in
            if let error { Log.error("Could not deliver notification: \(error)") }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2)
    }
}
