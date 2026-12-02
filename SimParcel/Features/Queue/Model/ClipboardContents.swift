import Foundation

enum ClipboardContents: Sendable {
    case urls([URL])
    case file(name: String, contents: @Sendable () throws -> Data)
}
