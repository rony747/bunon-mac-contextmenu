import Foundation

enum JobNotifications {
    static let didStart = Notification.Name("com.bunon.context.jobDidStart")
    static let didUpdate = Notification.Name("com.bunon.context.jobDidUpdate")
}

struct JobFailure: Codable, Identifiable, Equatable {
    var file: String
    var message: String

    var id: String { file + "\u{1F}" + message }
}

/// A durable snapshot of one conversion job. The child process that performs
/// the work writes it, so the host app can show progress, cancel the job, and
/// keep its per-file results after the child exits.
struct ConversionJobStatus: Codable, Identifiable, Equatable {
    enum State: String, Codable {
        case running
        case completed
        case failed
        case cancelled
    }

    var id: String
    var kind: ConversionJob.Kind
    var targetFormat: String
    var files: [String]
    var completedFiles: Int = 0
    var currentFile: String?
    var currentFileProgress: Double = 0
    var outputs: [String] = []
    var failures: [JobFailure] = []
    var state: State = .running
    var startedAt: Date = Date()
    var finishedAt: Date?

    var isFinished: Bool { state != .running }
    var fileCount: Int { files.count }
    var succeeded: Int { outputs.count }
    var failed: Int { failures.count }

    var fractionCompleted: Double {
        guard fileCount > 0 else { return 0 }
        let inFlight = state == .running ? currentFileProgress : 0
        let processed = Double(completedFiles) + inFlight
        return min(1, max(0, processed / Double(fileCount)))
    }

    var targetFormatName: String {
        switch kind {
        case .image:
            return ImageFormat(rawValue: targetFormat)?.displayName ?? targetFormat.uppercased()
        case .video:
            return VideoFormat(rawValue: targetFormat)?.displayName ?? targetFormat.uppercased()
        }
    }

    var title: String {
        if fileCount == 1, let first = files.first {
            return "\(URL(fileURLWithPath: first).lastPathComponent) → \(targetFormatName)"
        }
        let noun = kind == .image ? "image" : "video"
        return "\(fileCount) \(noun)\(fileCount == 1 ? "" : "s") → \(targetFormatName)"
    }

    var currentFileName: String? {
        currentFile.map { URL(fileURLWithPath: $0).lastPathComponent }
    }
}

enum JobFiles {
    static func statusURL(id: String) -> URL {
        AppPaths.jobsDirectory.appendingPathComponent("\(id).status.json")
    }

    static func cancelURL(id: String) -> URL {
        AppPaths.jobsDirectory.appendingPathComponent("\(id).cancel")
    }

    static func requestCancel(id: String) throws {
        try FileManager.default.createDirectory(at: AppPaths.jobsDirectory, withIntermediateDirectories: true)
        try Data().write(to: cancelURL(id: id), options: .atomic)
    }

    static func isCancellationRequested(id: String) -> Bool {
        FileManager.default.fileExists(atPath: cancelURL(id: id).path)
    }

    static func removeCancelMarker(id: String) {
        try? FileManager.default.removeItem(at: cancelURL(id: id))
    }

    static func removeStatus(id: String) {
        try? FileManager.default.removeItem(at: statusURL(id: id))
    }

    static func loadStatuses() -> [ConversionJobStatus] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: AppPaths.jobsDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return files.compactMap { url in
            guard url.lastPathComponent.hasSuffix(".status.json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(ConversionJobStatus.self, from: data)
        }
    }
}

final class JobCancellation {
    private let jobID: String
    private let lock = NSLock()
    private var requested = false

    init(jobID: String) {
        self.jobID = jobID
    }

    var isCancellationRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        if requested { return true }
        if JobFiles.isCancellationRequested(id: jobID) {
            requested = true
        }
        return requested
    }

    func finish() {
        JobFiles.removeCancelMarker(id: jobID)
    }
}

/// Thread-safe writer used by the conversion runner. Updates can come from
/// the runner's loop and from ffmpeg's progress stream.
final class JobStatusReporter {
    private let queue = DispatchQueue(label: "com.bunon.context.job-status")
    private let url: URL
    private var status: ConversionJobStatus

    init(job: ConversionJob) {
        self.url = JobFiles.statusURL(id: job.id)
        self.status = ConversionJobStatus(
            id: job.id,
            kind: job.kind,
            targetFormat: job.kind == .image ? (job.image?.format ?? "") : (job.video?.format ?? ""),
            files: job.files
        )
        queue.sync { persistLocked() }
    }

    func beginFile(_ path: String) {
        update {
            $0.currentFile = path
            $0.currentFileProgress = 0
        }
    }

    func setProgress(_ value: Double) {
        update {
            $0.currentFileProgress = min(1, max(0, value))
        }
    }

    func completeFile(_ output: URL) {
        update {
            $0.completedFiles += 1
            $0.outputs.append(output.path)
            $0.currentFile = nil
            $0.currentFileProgress = 0
        }
    }

    func failFile(_ file: String, message: String) {
        update {
            $0.completedFiles += 1
            $0.failures.append(JobFailure(file: file, message: message))
            $0.currentFile = nil
            $0.currentFileProgress = 0
        }
    }

    func finish(state: ConversionJobStatus.State) {
        update {
            $0.state = state
            $0.finishedAt = Date()
            $0.currentFile = nil
            $0.currentFileProgress = 0
        }
        JobFiles.removeCancelMarker(id: status.id)
        // The host shows live progress by polling, but wake it immediately so
        // a finished job never sits at "Running" waiting for the next tick.
        DistributedNotificationCenter.default().postNotificationName(
            JobNotifications.didUpdate,
            object: status.id,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    private func update(_ mutate: (inout ConversionJobStatus) -> Void) {
        queue.sync {
            mutate(&status)
            persistLocked()
        }
    }

    private func persistLocked() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(status) else { return }
        try? FileManager.default.createDirectory(at: AppPaths.jobsDirectory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
