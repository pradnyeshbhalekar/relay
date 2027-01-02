import AppKit
import UniformTypeIdentifiers

/// What's on this Mac's clipboard, as something that can go to the phone.
enum Copied: Equatable {
    case text(String), files([URL])

    /// Photos become a file, which the phone saves and also puts on its clipboard.
    static func read(_ clipboard: NSPasteboard = .general) -> Copied? {
        let files = clipboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { return .files(files) }
        let text = clipboard.string(forType: .string) ?? ""
        // Browsers add the picture's address to a copied picture. Other apps add a picture to copied text.
        if text.isEmpty || WebLink.parse(text) != nil, let photo = photo(on: clipboard) { return .files([photo]) }
        return text.isEmpty ? nil : .text(text)
    }

    private static let folder = FileManager.default.temporaryDirectory.appending(path: "Copied photos")

    /// Whether this file is a copied photo, and not one chosen to be sent.
    static func isPhoto(_ file: URL) -> Bool { file.deletingLastPathComponent().path == folder.path }

    private static func photo(on clipboard: NSPasteboard) -> URL? {
        for type in [UTType.jpeg, .heic, .gif, .png] {
            if let data = clipboard.data(forType: .init(type.identifier)), !data.isEmpty { return save(data, as: type) }
        }
        // What most Mac apps copy, but phones can't open it.
        guard let data = clipboard.data(forType: .tiff),
            let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return nil }
        return save(png, as: .png)
    }

    private static func save(_ data: Data, as type: UTType) -> URL? {
        removeOld(in: folder)
        let time = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: .current))
        let file = folder.appending(path: "Copied photo \(time).\(type.preferredFilenameExtension ?? "png")")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
            return file
        } catch { return nil }
    }

    /// Newer ones may still be on their way, or be tried again.
    private static func removeOld(in folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date < .now - 3600 { try? FileManager.default.removeItem(at: file) }
        }
    }
}
