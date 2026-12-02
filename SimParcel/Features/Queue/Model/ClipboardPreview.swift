import Foundation

/// Clipboard content SimParcel can paste, read from pasteboard types without reading the data.
enum ClipboardPreview: Equatable, Sendable {
    case files(Int)
    case link
    case image

    var symbolName: String {
        switch self {
        case .files(let count):
            count == 1 ? "doc" : "doc.on.doc"
        case .link:
            "link"
        case .image:
            "photo"
        }
    }

    var title: String {
        switch self {
        case .files(let count):
            count == 1
                ? String(localized: "simulators.clipboard.fileTitle")
                : String(format: String(localized: "simulators.clipboard.filesTitle"), count)
        case .link:
            String(localized: "simulators.clipboard.linkTitle")
        case .image:
            String(localized: "simulators.clipboard.imageTitle")
        }
    }

    var pasteButtonTitle: String {
        switch self {
        case .files(let count):
            count == 1
                ? String(localized: "queue.pasteFileButton")
                : String(format: String(localized: "queue.pasteFilesButton"), count)
        case .link:
            String(localized: "queue.pasteLinkButton")
        case .image:
            String(localized: "queue.pasteImageButton")
        }
    }

    var hint: String {
        switch self {
        case .files:
            String(localized: "simulators.clipboard.filesHint")
        case .link:
            String(localized: "simulators.clipboard.linkHint")
        case .image:
            String(localized: "simulators.clipboard.imageHint")
        }
    }
}
