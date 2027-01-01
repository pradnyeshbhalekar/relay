import AppKit
import Observation
import UniformTypeIdentifiers

/// A file or folder on the phone.
struct PhoneFile: Equatable, Identifiable, Sendable {
    /// From the top of the phone's storage, with "/" in between.
    let path, name: String
    let isFolder: Bool
    let size: Int
    let modified: Date
    var id: String { path }

    private var type: UTType? { UTType(filenameExtension: (name as NSString).pathExtension) }

    var hasPicture: Bool { !isFolder && type.map { $0.conforms(to: .image) || $0.conforms(to: .movie) } == true }

    @MainActor var icon: NSImage { NSWorkspace.shared.icon(for: isFolder ? .folder : type ?? .data) }

    /// Other kinds could run something, so those are only shown in Finder.
    static func isSafeToOpen(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        if [UTType.sourceCode, .executable, .svg].contains(where: type.conforms) { return false }
        return [UTType.image, .audiovisualContent, .pdf, .plainText].contains { type.conforms(to: $0) }
    }
}

/// Looks through the phone's files. Nothing is kept on this Mac unless you open or save it.
@MainActor @Observable
final class PhoneFiles {
    private(set) var path = ""
    private(set) var items: [PhoneFile] = []
    private(set) var hasMore = false
    private(set) var isLoading = false
    private(set) var error: RelayError?
    private(set) var pictures: [String: NSImage] = [:]
    /// Asked for, but not here yet.
    private(set) var fetching: [String: String] = [:]

    /// Shown in Quick Look. Set back to nil when you close it.
    var previewed: URL? { didSet { if previewed == nil && oldValue != nil { stopPreview() } } }

    @ObservationIgnored private var previewing: String?
    /// Kept while you look around, so going back to one is instant.
    @ObservationIgnored private var previews: [(file: PhoneFile, url: URL)] = []
    @ObservationIgnored private let companion: Companion
    @ObservationIgnored private var opening: Set<String> = []
    @ObservationIgnored private var wanted: [PhoneFile] = []
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var workers = 0
    @ObservationIgnored private var visit = 0

    init(companion: Companion) {
        self.companion = companion
        companion.onFetched = { [weak self] in self?.fetched($0, file: $1) }
    }

    /// Each folder on the way here, from the top.
    var trail: [(name: String, path: String)] {
        var all = [(name: "Phone", path: "")], path = ""
        for part in self.path.split(separator: "/") {
            path += path.isEmpty ? String(part) : "/" + part
            all.append((String(part), path))
        }
        return all
    }

    func open(_ path: String) {
        visit += 1
        let visit = visit
        if path != self.path {
            self.path = path
            items = []
            pictures = [:]
            hasMore = false
        }
        wanted = []
        asked = Set(pictures.keys)
        error = nil
        isLoading = true
        Task {
            do {
                let list = try await companion.listFiles(path)
                guard visit == self.visit else { return }
                items = list.items
                hasMore = list.hasMore
            } catch {
                guard visit == self.visit else { return }
                items = []
                self.error = error as? RelayError ?? .commandFailed
            }
            isLoading = false
        }
    }

    func reload() { open(path) }

    /// Forgets everything, such as when the phone goes away.
    func close() {
        visit += 1
        previewed = nil
        stopPreview()
        for preview in previews { companion.discardQuiet(preview.url) }
        previews = []
        items = []
        pictures = [:]
        wanted = []
        asked = []
        fetching = [:]
        opening = []
        isLoading = false
        error = nil
    }

    /// Called as rows appear. A few at a time, the ones on screen first.
    func wantPicture(of file: PhoneFile) {
        guard file.hasPicture, asked.insert(file.path).inserted else { return }
        wanted.append(file)
        guard workers < 3 else { return }
        workers += 1
        Task {
            while let next = wanted.popLast() {
                let visit = visit
                if let data = try? await companion.thumbnail(next.path), visit == self.visit, let image = NSImage(data: data) {
                    pictures[next.path] = image
                }
            }
            workers -= 1
        }
    }

    /// Saves it in Downloads, and then opens it if you asked for that.
    func fetch(_ file: PhoneFile, opens: Bool) {
        guard !file.isFolder, !fetching.values.contains(file.path) else { return }
        let id = UUID().uuidString
        fetching[id] = file.path
        if opens { opening.insert(id) }
        error = nil
        Task {
            do { try await companion.fetchFile(file.path, as: id) } catch {
                fetching[id] = nil
                opening.remove(id)
                self.error = error as? RelayError ?? .commandFailed
            }
        }
    }

    /// Shows it without saving it in Downloads.
    func preview(_ file: PhoneFile) {
        stopPreview()
        guard !file.isFolder else { return }
        error = nil
        if let ready = previews.first(where: { $0.file == file }) {
            previewed = ready.url
            return
        }
        let id = UUID().uuidString
        previewing = id
        fetching[id] = file.path
        Task {
            do {
                try await companion.fetchFile(file.path, as: id) { [weak self] in self?.previewFetched(id, file, $0) }
            } catch {
                guard fetching.removeValue(forKey: id) != nil else { return }
                previewing = nil
                self.error = error as? RelayError ?? .commandFailed
            }
        }
    }

    /// Stops one that's still on its way.
    private func stopPreview() {
        guard let id = previewing else { return }
        previewing = nil
        if fetching.removeValue(forKey: id) != nil { companion.cancelFetch(id) }
    }

    private func previewFetched(_ id: String, _ file: PhoneFile, _ url: URL?) {
        guard fetching.removeValue(forKey: id) != nil, previewing == id else {
            if let url { companion.discardQuiet(url) }
            return
        }
        previewing = nil
        guard let url else {
            error = .fileNotFetched
            return
        }
        previews.append((file, url))
        previewed = url
        if previews.count > 20 { companion.discardQuiet(previews.removeFirst().url) }
    }

    func cancelFetch(of file: PhoneFile) {
        for (id, path) in fetching where path == file.path {
            companion.cancelFetch(id)
            fetching[id] = nil
            opening.remove(id)
            if previewing == id { previewing = nil }
        }
    }

    private func fetched(_ id: String, file: URL?) {
        guard fetching.removeValue(forKey: id) != nil else { return }
        guard let file else {
            opening.remove(id)
            error = .fileNotFetched
            return
        }
        guard opening.remove(id) != nil else { return }
        if PhoneFile.isSafeToOpen(file) {
            NSWorkspace.shared.open(file)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}
