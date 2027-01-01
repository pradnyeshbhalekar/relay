import QuickLook
import SwiftUI

/// The phone's files, one folder at a time.
struct FilesPage: View {
    let companion: Companion
    @Bindable var files: PhoneFiles
    @State private var arrows: Any?
    @State private var search = ""
    @State private var selected: String?
    @AppStorage("filesByName") private var sortsByName = false

    private static let shortcuts = [
        ("Camera", "camera", "DCIM/Camera"), ("Screenshots", "camera.viewfinder", "Pictures/Screenshots"),
        ("Downloads", "arrow.down.circle", "Download"), ("All files", "folder", ""),
    ]

    private var isReady: Bool { companion.state == .connected && !companion.isAway && companion.info?.canBrowse == true }

    private var shown: [PhoneFile] {
        let found = search.isEmpty ? files.items : files.items.filter { $0.name.localizedStandardContains(search) }
        // Folders first. The phone already sorts by date.
        let sorted = sortsByName ? found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : found
        return sorted.filter(\.isFolder) + sorted.filter { !$0.isFolder }
    }

    var body: some View {
        Group {
            if isReady { browser } else { unavailable }
        }
        .onChange(of: isReady, initial: true) { if $1 { files.reload() } else { files.close() } }
        .onChange(of: files.path) { search = ""; selected = nil }
        .quickLookPreview($files.previewed)
        .onChange(of: files.previewed != nil) { watchArrows($1) }
        .onDisappear { files.previewed = nil; watchArrows(false) }
    }

    /// The preview has the keyboard while it's open, so the arrow keys have to be passed on to the list.
    private func watchArrows(_ isOn: Bool) {
        if let arrows { NSEvent.removeMonitor(arrows) }
        arrows = isOn ? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let step = [125: 1, 126: -1][event.keyCode] else { return event }
            return MainActor.assumeIsolated { move(step) } ? nil : event
        } : nil
    }

    private func move(_ step: Int) -> Bool {
        let all = shown.filter { !$0.isFolder }
        guard let index = all.firstIndex(where: { $0.path == selected }) else { return false }
        if all.indices.contains(index + step) {
            selected = all[index + step].path
            files.preview(all[index + step])
        }
        return true
    }

    private var browser: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Self.shortcuts, id: \.2) { name, symbol, path in
                    Button { files.open(path) } label: { Label(name, systemImage: symbol) }
                        .tint(files.path == path ? .brand : nil)
                }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 12)
            trail.padding(.horizontal, 16).padding(.vertical, 8)
            Divider()
            list
            if let error = files.error, !files.items.isEmpty { ErrorText(error.message).padding(12) }
            if companion.receivedFile != nil {
                Divider()
                IncomingRow(companion: companion).padding(12)
            }
        }
        .searchable(text: $search, prompt: "Search this folder")
        .toolbar {
            Picker("Sort", selection: $sortsByName) {
                Text("Newest").tag(false)
                Text("Name").tag(true)
            }
            Button { files.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }.help("Reload this folder")
        }
    }

    private var trail: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(files.trail, id: \.path) { step in
                    if !step.path.isEmpty {
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    Button(step.name) { files.open(step.path) }
                        .buttonStyle(.plain)
                        .foregroundStyle(step.path == files.path ? .primary : .secondary)
                }
                Spacer(minLength: 0)
            }
            .font(.callout)
        }
        .scrollIndicators(.hidden)
    }

    private var list: some View {
        List(selection: $selected) {
            ForEach(shown) { file in
                PhoneFileRow(file: file, files: files).tag(file.path)
            }
            if files.hasMore {
                Text("Only the newest 2,000 are shown.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .onKeyPress(.space) {
            guard let selected, let file = file([selected]), !file.isFolder else { return .ignored }
            files.preview(file)
            return .handled
        }
        .contextMenu(forSelectionType: String.self) { paths in
            if let file = file(paths) {
                if file.isFolder {
                    Button("Open") { files.open(file.path) }
                } else {
                    Button("Open") { files.fetch(file, opens: true) }
                    Button("Quick Look") { files.preview(file) }
                    Button("Save to Downloads") { files.fetch(file, opens: false) }
                }
            }
        } primaryAction: { paths in
            guard let file = file(paths) else { return }
            if file.isFolder { files.open(file.path) } else { files.fetch(file, opens: true) }
        }
        .overlay {
            if files.isLoading && files.items.isEmpty {
                ProgressView()
            } else if let error = files.error, files.items.isEmpty {
                ContentUnavailableView("Can't show this folder", systemImage: "folder", description: Text(error.message))
            } else if shown.isEmpty {
                ContentUnavailableView(search.isEmpty ? "Nothing here" : "No matches", systemImage: search.isEmpty ? "folder" : "magnifyingglass")
            }
        }
    }

    private func file(_ paths: Set<String>) -> PhoneFile? { files.items.first { paths.contains($0.path) } }

    private var unavailable: some View {
        let (title, text) = if companion.state != .connected {
            ("Phone not connected", "Your phone's files show up here once it is.")
        } else if companion.isAway {
            ("You're away from your phone's Wi-Fi", "Files need the phone and this Mac on the same Wi-Fi.")
        } else if companion.info?.canBrowse == false {
            ("See your phone's files here", "On your phone, open Relay, then Settings > Permissions, and turn on Phone files. Relay only looks and copies. It never changes or deletes anything.")
        } else {
            ("Update Relay on your phone", "This needs the newest version there.")
        }
        return ContentUnavailableView(title, systemImage: "folder", description: Text(text))
    }
}

private struct PhoneFileRow: View {
    let file: PhoneFile
    let files: PhoneFiles

    private var isFetching: Bool { files.fetching.values.contains(file.path) }

    var body: some View {
        HStack(spacing: 10) {
            picture.frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 8)
            if isFetching {
                ProgressView().controlSize(.small)
                Button { files.cancelFetch(of: file) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Cancel").accessibilityLabel("Cancel")
            } else if file.isFolder {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
            } else {
                Button { files.fetch(file, opens: false) } label: { Image(systemName: "arrow.down.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Save to Downloads").accessibilityLabel("Save to Downloads")
            }
        }
        .padding(.vertical, 2)
        .onAppear { files.wantPicture(of: file) }
    }

    @ViewBuilder private var picture: some View {
        if let image = files.pictures[file.path] {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
        } else {
            Image(nsImage: file.icon).resizable().accessibilityHidden(true)
        }
    }

    private var detail: String {
        let date = file.modified.formatted(date: .abbreviated, time: .shortened)
        return file.isFolder ? date : "\(file.size.formatted(.byteCount(style: .file))) · \(date)"
    }
}
