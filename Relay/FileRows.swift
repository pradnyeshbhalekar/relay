import SwiftUI

// Files on their way to and from the phone, for both the window and the menu.

/// Files going to the phone, one after the other.
struct OutgoingFiles: Equatable {
    enum Stage: Equatable { case sending, done, failed(String) }

    var files: [URL]
    var index = 0
    /// How much of the current file the phone has, from 0 to 1.
    var progress = 0.0
    var stage = Stage.sending

    var name: String { files[min(index, files.count - 1)].lastPathComponent }
    var remaining: [URL] { Array(files.dropFirst(index)) }
}

/// The latest file from the phone. It has no place until it's in Downloads.
struct ReceivedFile: Equatable {
    let id, name: String
    /// How much of it is here, from 0 to 1. Nil if the phone doesn't know how big it is.
    var progress: Double?
    var url: URL?
}

struct FileRows: View {
    let companion: Companion

    var body: some View {
        if let sending = companion.sending { OutgoingRow(companion: companion, sending: sending) }
        IncomingRow(companion: companion)
    }
}

private struct OutgoingRow: View {
    let companion: Companion
    let sending: OutgoingFiles

    var body: some View {
        FileRow(icon: NSWorkspace.shared.icon(forFile: sending.files[min(sending.index, sending.files.count - 1)].path),
            title: title, detail: detail, isProblem: isProblem,
            progress: sending.stage == .sending ? .some(sending.progress) : nil) {
            switch sending.stage {
            case .sending:
                CloseButton(title: "Cancel sending") { companion.cancelFiles() }
            case .done:
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green).accessibilityHidden(true)
            case .failed:
                Button("Try again") { companion.retryFiles() }.disabled(!companion.canSendFiles)
                CloseButton(title: "Dismiss") { companion.cancelFiles() }
            }
        }
    }

    private var isProblem: Bool { if case .failed = sending.stage { true } else { false } }

    private var title: String {
        sending.stage == .done && sending.files.count > 1 ? "\(sending.files.count) files" : sending.name
    }

    private var detail: String {
        switch sending.stage {
        case .sending:
            let percent = "\(Int(sending.progress * 100))%"
            return sending.files.count > 1 ? "\(sending.index + 1) of \(sending.files.count) · \(percent)" : "Sending · \(percent)"
        case .done: return "Sent to your phone"
        case .failed(let problem): return problem
        }
    }
}

struct IncomingRow: View {
    let companion: Companion

    var body: some View {
        if let file = companion.receivedFile { row(for: file) }
    }

    private func row(for file: ReceivedFile) -> some View {
        FileRow(icon: file.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .init(filenameExtension: (file.name as NSString).pathExtension) ?? .data),
            title: file.url?.lastPathComponent ?? file.name, detail: file.url != nil ? "In Downloads" : file.progress.map { "Receiving · \(Int($0 * 100))%" } ?? "Receiving…",
            progress: file.url == nil ? .some(file.progress) : nil) {
            if let url = file.url {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.help("Shows it in Finder")
                CloseButton(title: "Dismiss") { companion.dismissReceived() }
            }
        }
    }
}

private struct FileRow<Buttons: View>: View {
    let icon: NSImage
    let title, detail: String
    var isProblem = false
    /// Nil for no bar, and a bar without an end if there's nothing to measure.
    let progress: Double??
    @ViewBuilder let buttons: Buttons

    var body: some View {
        GroupBox {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(nsImage: icon).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(title)
                        Text(detail).font(.caption).monospacedDigit().foregroundStyle(isProblem ? .red : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 4)
                    buttons
                }
                if let progress {
                    ProgressView(value: progress).progressViewStyle(.linear).tint(.brand).accessibilityHidden(true)
                }
            }
            .padding(6)
        }
    }
}

private struct CloseButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Sends files that are dropped anywhere on it.
struct FileDrop: ViewModifier {
    let companion: Companion
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { files, _ in
                let files = files.filter(\.isFileURL)
                guard companion.canSendFiles, !files.isEmpty else { return false }
                // Later, because it may ask about mobile data, and Finder waits for an answer to the drop.
                Task { Sending.files(files, to: companion) }
                return true
            } isTargeted: { isOver = $0 }
            .overlay { if isOver { DropHint(problem: companion.fileHint) } }
    }
}

struct DropHint: View {
    let problem: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: problem == nil ? "arrow.down.circle.fill" : "wifi.slash")
                .font(.system(size: 36)).foregroundStyle(problem == nil ? Color.brand : .secondary)
            Text(problem ?? "Drop to send to your phone").font(.title3.weight(.medium)).multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(problem == nil ? Color.brand : .secondary, style: .init(lineWidth: 2, dash: [8, 6]))
                .padding(12)
        }
        .allowsHitTesting(false)
    }
}

extension Companion {
    var canSendFiles: Bool { fileHint == nil }

    /// Why files can't be sent right now.
    var fileHint: String? {
        if state != .connected { return "Your phone isn't connected" }
        if isAway { return "Files need the same Wi-Fi as your phone" }
        return info?.canShare == true ? nil : "Update Relay on your phone to send files"
    }
}
