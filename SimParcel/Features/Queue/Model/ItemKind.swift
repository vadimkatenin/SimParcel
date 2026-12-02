import Foundation
import UniformTypeIdentifiers

enum ItemKind: Sendable, Hashable {
    case photo
    case video
    case livePhoto
    case contact
    case app
    case push
    case link
    /// Any other file, copied to the Files app's On My iPhone folder.
    case file

    /// Classifies a dropped URL. Files that aren't media, contacts, apps or push payloads go to the Files app.
    init?(url: URL) {
        guard url.isFileURL else {
            // Web links and custom-scheme deep links open in the simulator.
            guard let scheme = url.scheme, !scheme.isEmpty else {
                return nil
            }
            self = .link
            return
        }

        // Checked by extension: without the file system, UTType can't tell that ".app" is an app bundle.
        switch url.pathExtension.lowercased() {
        case "apns":
            self = .push
            return
        case "app":
            self = .app
            return
        default:
            break
        }

        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .vCard) == true {
            self = .contact
        } else if type?.conforms(to: .image) == true {
            self = .photo
        } else if type?.conforms(to: .movie) == true {
            self = .video
        } else {
            self = .file
        }
    }

    var title: String {
        switch self {
        case .photo: "Photo"
        case .video: "Video"
        case .livePhoto: "Live Photo"
        case .contact: "Contact"
        case .app: "App"
        case .push: "Push Notification"
        case .link: "Link"
        case .file: "File"
        }
    }

    var isMedia: Bool {
        [.photo, .video, .livePhoto].contains(self)
    }

    /// Apps are installed first so that push notifications and links sent in the same batch can reach them.
    var sendOrder: Int {
        switch self {
        case .app: 0
        case .photo, .video, .livePhoto, .contact, .file: 1
        case .push: 2
        case .link: 3
        }
    }
}
