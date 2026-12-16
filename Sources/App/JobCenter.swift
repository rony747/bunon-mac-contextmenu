import Foundation
import Combine

/// Host-side view of conversion jobs. The work happens in short-lived child
/// processes, so the center follows `<job>.status.json` files instead of
/// owning those processes directly.
final class JobCenter: ObservableObject {
    static let shared = JobCenter()

    @Published private(set) var jobs: [ConversionJobStatus] = []
    @Published private(set) var cancellingIDs: Set<String> = []

    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var startObserver: NSObjectProtocol?
    private var updateObserver: NSObjectProtocol?
    private var viewerCount = 0

    private init() {
        startObserver = DistributedNotificationCenter.default().addObserver(
            forName: JobNotifications.didStart,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
        updateObserver = DistributedNotificationCenter.default().addObserver(
            forName: JobNotifications.didUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    deinit {
        timer?.invalidate()
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        if let startObserver {
            DistributedNotificationCenter.default().removeObserver(startObserver)
        }
        if let updateObserver {
            DistributedNotificationCenter.default().removeObserver(updateObserver)
        }
    }

    var activeJobs: [ConversionJobStatus] {
        jobs.filter { !$0.isFinished }
    }

    var finishedJobs: [ConversionJobStatus] {
        jobs.filter(\.isFinished)
    }

    var hasActiveJobs: Bool {
        jobs.contains { !$0.isFinished }
    }

    func refresh() {
        let loaded = JobFiles.loadStatuses()
        var activeCancellations = cancellingIDs
        let activeIDs = Set(loaded.filter { !$0.isFinished }.map(\.id))
        for id in activeCancellations where !activeIDs.contains(id) {
            activeCancellations.remove(id)
        }
        if activeCancellations != cancellingIDs {
            cancellingIDs = activeCancellations
        }

        let sorted = loaded.sorted { lhs, rhs in
            if lhs.isFinished != rhs.isFinished { return !lhs.isFinished }
            return lhs.startedAt > rhs.startedAt
        }
        if sorted != jobs {
            jobs = sorted
        }
        updatePolling()
    }

    func cancel(_ job: ConversionJobStatus) {
        guard !job.isFinished else { return }
        do {
            try JobFiles.requestCancel(id: job.id)
            var updated = cancellingIDs
            updated.insert(job.id)
            cancellingIDs = updated
        } catch {
            Log.error("Could not request cancellation for job \(job.id): \(error)")
        }
    }

    func cancelAll() {
        for job in activeJobs {
            cancel(job)
        }
    }

    func clearFinished() {
        for job in jobs where job.isFinished {
            JobFiles.removeStatus(id: job.id)
            JobFiles.removeCancelMarker(id: job.id)
        }
        refresh()
    }

    func viewerDidAppear() {
        viewerCount += 1
        refresh()
    }

    func viewerDidDisappear() {
        viewerCount = max(0, viewerCount - 1)
        updatePolling()
    }

    private func updatePolling() {
        guard hasActiveJobs || viewerCount > 0 else {
            timer?.invalidate()
            timer = nil
            if let activity {
                ProcessInfo.processInfo.endActivity(activity)
                self.activity = nil
            }
            return
        }
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Showing conversion progress"
            )
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
