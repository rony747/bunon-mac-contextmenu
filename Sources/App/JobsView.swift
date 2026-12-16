import AppKit
import SwiftUI

struct JobsView: View {
    @ObservedObject private var center = JobCenter.shared

    var body: some View {
        VStack(spacing: 0) {
            if center.jobs.isEmpty {
                ContentUnavailableView(
                    "No Conversions Yet",
                    systemImage: "arrow.triangle.2.circlepath",
                    description: Text("Convert files from Finder and their progress and results will appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(center.jobs) { job in
                            JobCard(job: job, isCancelling: center.cancellingIDs.contains(job.id)) {
                                center.cancel(job)
                            }
                        }
                    }
                    .padding(16)
                }
            }

            Divider()
            HStack(spacing: 12) {
                Text("\(center.jobs.count) job\(center.jobs.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Logs") {
                    NSWorkspace.shared.open(AppPaths.logsDirectory)
                }
                Button("Clear Finished") {
                    center.clearFinished()
                }
                .disabled(center.finishedJobs.isEmpty)
            }
            .padding(12)
        }
        .frame(minWidth: 600, minHeight: 380)
    }
}

private struct JobCard: View {
    let job: ConversionJobStatus
    let isCancelling: Bool
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: job.kind == .image ? "photo" : "film")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.title)
                        .font(.headline)
                        .lineLimit(2)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                JobStateBadge(state: job.state)
            }

            if !job.isFinished {
                ProgressView(value: job.fractionCompleted)
                    .progressViewStyle(.linear)
                HStack(spacing: 10) {
                    Text("\(job.completedFiles) of \(job.fileCount) files · \(Int(job.fractionCompleted * 100))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let current = job.currentFileName {
                        Text(current)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button(isCancelling ? "Cancelling…" : "Cancel", role: .destructive) {
                        onCancel()
                    }
                    .disabled(isCancelling)
                }
            }

            if !job.outputs.isEmpty {
                outcomeSection(title: job.outputs.count == 1 ? "Converted File" : "Converted Files") {
                    ForEach(job.outputs, id: \.self) { path in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .accessibilityLabel("Converted")
                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button("Reveal") {
                                NSWorkspace.shared.activateFileViewerSelecting([
                                    URL(fileURLWithPath: path)
                                ])
                            }
                            .buttonStyle(.borderless)
                        }
                        .font(.callout)
                    }
                }
            }

            if !job.failures.isEmpty {
                outcomeSection(title: job.failures.count == 1 ? "Failed File" : "Failed Files") {
                    ForEach(job.failures) { failure in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.red)
                                .accessibilityLabel("Failed")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(failure.file)
                                    .font(.callout)
                                Text(failure.message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.8))
        )
    }

    private var statusText: String {
        switch job.state {
        case .running:
            if let current = job.currentFileName {
                return "Converting \(current)"
            }
            return "Preparing conversion"
        case .completed:
            return "\(job.succeeded) file\(job.succeeded == 1 ? "" : "s") converted"
        case .failed:
            return "\(job.failed) of \(job.fileCount) file\(job.fileCount == 1 ? "" : "s") failed"
        case .cancelled:
            return "Cancelled after \(job.succeeded) converted file\(job.succeeded == 1 ? "" : "s")"
        }
    }

    @ViewBuilder
    private func outcomeSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }
}

private struct JobStateBadge: View {
    let state: ConversionJobStatus.State

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var title: String {
        switch state {
        case .running: return "Running"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    private var symbol: String {
        switch state {
        case .running: return "arrow.triangle.2.circlepath"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle.fill"
        }
    }

    private var color: Color {
        switch state {
        case .running: return .accentColor
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }
}
