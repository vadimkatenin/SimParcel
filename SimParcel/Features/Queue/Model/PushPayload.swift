import Foundation

enum PushPayload {
    static let targetBundleKey = "Simulator Target Bundle"

    /// Checks what `simctl push` needs when no bundle identifier is passed, so the error can say how to fix the file.
    static func validate(_ data: Data) throws(PushPayloadError) {
        guard data.count <= 4096 else {
            throw .tooLarge
        }

        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw .notJSONObject
        }

        guard object["aps"] is [String: Any] else {
            throw .missingAPS
        }

        guard let bundle = object[targetBundleKey] as? String, !bundle.isEmpty else {
            throw .missingTargetBundle
        }
    }
}
