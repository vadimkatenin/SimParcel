import Foundation

/// One entry in the queue.
///
/// Photos and videos that share a folder and a base name are kept together, so the still image and video
/// of a Live Photo reach `simctl addmedia` in the same call and import as a single Live Photo.
struct QueueItem: Identifiable, Hashable, Sendable {
    let id: String
    private(set) var urls: [URL]
    var failure: String?

    init(url: URL) {
        id = Self.key(for: url)
        urls = [url]
    }

    var kind: ItemKind {
        let kinds = urls.compactMap(ItemKind.init(url:))
        if kinds.contains(.photo) && kinds.contains(.video) {
            return .livePhoto
        }

        return kinds.first ?? .photo
    }

    var name: String {
        if kind == .link, let url = urls.first {
            return url.absoluteString
        }

        return urls.count == 1 ? urls[0].lastPathComponent : urls[0].deletingPathExtension().lastPathComponent
    }

    /// The file to show as a thumbnail: the still image for a Live Photo.
    var previewURL: URL {
        urls.first { ItemKind(url: $0) == .photo } ?? urls[0]
    }

    /// Adds supported URLs to a queue, merging the files of a Live Photo and skipping URLs that are already queued.
    static func merging(_ newURLs: [URL], into items: [QueueItem]) -> [QueueItem] {
        var items = items

        for url in newURLs where ItemKind(url: url) != nil {
            let key = key(for: url)
            if let index = items.firstIndex(where: { $0.id == key }) {
                if !items[index].urls.contains(url) {
                    items[index].urls.append(url)
                    items[index].failure = nil
                }
            } else {
                items.append(QueueItem(url: url))
            }
        }

        return items
    }

    private static func key(for url: URL) -> String {
        guard url.isFileURL else {
            return "link:\(url.absoluteString)"
        }

        let path = url.standardizedFileURL.path.lowercased()
        if ItemKind(url: url)?.isMedia == true {
            return "media:" + (path as NSString).deletingPathExtension
        }

        return "file:" + path
    }
}
