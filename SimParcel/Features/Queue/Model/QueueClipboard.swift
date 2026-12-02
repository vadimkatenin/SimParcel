import AppKit
import ImageIO
import UniformTypeIdentifiers

enum QueueClipboard {
    private enum ImageEncodingError: LocalizedError {
        case cannotEncode

        var errorDescription: String? {
            String(localized: "queue.clipboardImageError")
        }
    }

    /// Types that enable Edit ▸ Paste in the main window.
    static let pasteableTypes: [UTType] = [.fileURL, .url, .image, .plainText]

    /// Adds a snapshot of the current pasteboard to the send queue.
    @MainActor
    static func paste(from pasteboard: NSPasteboard = .general, into model: AppModel) async {
        guard !model.isSending else {
            return
        }

        switch snapshot(from: pasteboard) {
        case .urls(let urls):
            await model.add(urls)
        case .file(let name, let contents):
            await model.addClipboardFile(named: name, contents: contents)
        case nil:
            model.reportEmptyClipboard()
        }
    }

    /// Reads the host clipboard once; plain text that isn't a link returns `nil`.
    @MainActor
    static func snapshot(from pasteboard: NSPasteboard = .general) -> ClipboardContents? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        if !files.isEmpty {
            return .urls(files)
        }

        if let link = pasteboard.string(forType: .URL), let url = linkURL(from: link) {
            return .urls([url])
        }

        if let image = pasteboard.data(forType: .png) {
            return .file(name: "Clipboard.png") { image }
        }

        if let image = rasterImageData(from: pasteboard) {
            return .file(name: "Clipboard.png") { try pngData(from: image) }
        }

        guard let text = pasteboard.string(forType: .string), let url = linkURL(from: text) else {
            return nil
        }

        return .urls([url])
    }

    /// Reads types only, so it never shows the paste privacy prompt.
    /// `nil` also covers text that may be a web address; `preview()` detects those.
    @MainActor
    static func typePreview() -> ClipboardPreview? {
        let pasteboard = NSPasteboard.general
        let fileCount = pasteboard.pasteboardItems?.filter { $0.types.contains(.fileURL) }.count ?? 0
        if fileCount > 0 {
            return .files(fileCount)
        }

        let types = pasteboard.types ?? []
        if types.contains(.URL) {
            return .link
        }

        if types.contains(where: { UTType($0.rawValue)?.conforms(to: .image) == true }) {
            return .image
        }

        return nil
    }

    /// Also detects copied web addresses; reads the text only before macOS 15.4, which has no paste prompt.
    @MainActor
    static func preview() async -> ClipboardPreview? {
        if let preview = typePreview() {
            return preview
        }

        guard NSPasteboard.general.types?.contains(.string) == true else {
            return nil
        }

        guard #available(macOS 15.4, *) else {
            return NSPasteboard.general.string(forType: .string).flatMap(linkURL) == nil ? nil : .link
        }

        return await containsProbableWebURL() ? .link : nil
    }

    @available(macOS 15.4, *)
    private nonisolated static func containsProbableWebURL() async -> Bool {
        let patterns = try? await NSPasteboard.general.detectedPatterns(for: [\.probableWebURL])
        return patterns?.isEmpty == false
    }

    /// Accepts a URL with a scheme, or text that is entirely a web address such as `example.com`.
    private static func linkURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed, encodingInvalidCharacters: false), url.scheme != nil {
            return url.isFileURL ? nil : url
        }

        let fullRange = NSRange(trimmed.startIndex..., in: trimmed)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
              let match = detector.firstMatch(in: trimmed, range: fullRange),
              match.range == fullRange,
              let url = match.url, !url.isFileURL else {
            return nil
        }

        return url
    }

    @MainActor
    private static func rasterImageData(from pasteboard: NSPasteboard) -> Data? {
        let types = pasteboard.types ?? []
        return types.lazy
            .filter { UTType($0.rawValue)?.conforms(to: .image) == true }
            .compactMap { pasteboard.data(forType: $0) }
            .first
    }

    private static func pngData(from data: Data) throws -> Data {
        let png = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw ImageEncodingError.cannotEncode
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageEncodingError.cannotEncode
        }

        return png as Data
    }
}
