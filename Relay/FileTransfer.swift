import Foundation

/// A file from the phone, kept in a temporary folder until it's complete.
final class IncomingFile {
    let id, name: String
    private let part: URL
    private let handle: FileHandle
    private(set) var size = 0
    /// What the phone says it will be, if it knows.
    var total: Int?
    /// Set if this Mac asked for it.
    var fetch: String?

    init(id: String, name: String) throws {
        self.id = id
        self.name = Self.safeName(name)
        part = .temporaryDirectory.appending(path: "Relay-\(UUID().uuidString)")
        try Data().write(to: part, options: .withoutOverwriting)
        handle = try FileHandle(forWritingTo: part)
    }

    func add(_ data: Data) throws {
        try handle.write(contentsOf: data)
        size += data.count
    }

    func discard() {
        try? handle.close()
        try? FileManager.default.removeItem(at: part)
    }

    /// Returns the finished temporary file.
    func finish(expected: Int?) throws -> URL {
        try handle.close()
        guard size == expected else { throw RelayError.fileNotSaved }
        return part
    }

    /// The phone's name for it, without anything that could place it in another folder or hide it.
    static func safeName(_ name: String) -> String {
        let blocked = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        var safe = name.components(separatedBy: blocked).joined(separator: "_")
            .trimmingCharacters(in: .whitespaces)
        safe = String(safe.drop { $0 == "." })
        // macOS allows 255 bytes, and a number may be added. The ending says what kind of file it is.
        let ending = (safe as NSString).pathExtension
        if safe.utf8.count > 200 {
            var stem = (safe as NSString).deletingPathExtension
            let kept = ending.utf8.count <= 20 && !ending.isEmpty ? "." + ending : ""
            while stem.utf8.count + kept.utf8.count > 200 { stem.removeLast() }
            safe = stem + kept
        }
        return safe.isEmpty ? "File" : safe
    }

    /// Moves it into the folder without replacing anything. Runs in the background, because
    /// macOS may first ask whether Relay can use Downloads.
    @concurrent
    static func save(_ part: URL, as name: String, in folder: URL) async throws -> URL {
        do {
            // Marks it as downloaded, so macOS checks it before opening.
            var part = part
            var values = URLResourceValues()
            values.quarantineProperties = [
                kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
                kLSQuarantineAgentNameKey as String: "Relay",
            ]
            try part.setResourceValues(values)

            let ending = (name as NSString).pathExtension
            let stem = (name as NSString).deletingPathExtension
            for number in 1...1000 {
                let next = number == 1 ? name : "\(stem) \(number)" + (ending.isEmpty ? "" : ".\(ending)")
                let place = folder.appending(path: next, directoryHint: .notDirectory)
                do {
                    try FileManager.default.moveItem(at: part, to: place)
                    return place
                } catch CocoaError.fileWriteFileExists {}
            }
            throw RelayError.fileNotSaved
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw RelayError.fileNotSaved
        }
    }
}
