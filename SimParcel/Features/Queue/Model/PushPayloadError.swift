import Foundation

enum PushPayloadError: LocalizedError, Equatable {
    case tooLarge
    case notJSONObject
    case missingAPS
    case missingTargetBundle

    var errorDescription: String? {
        switch self {
        case .tooLarge:
            "The payload is larger than 4 KB."
        case .notJSONObject:
            "The payload must be a JSON object."
        case .missingAPS:
            "The payload needs an \"aps\" dictionary."
        case .missingTargetBundle:
            "Add a \"\(PushPayload.targetBundleKey)\" key with your app’s bundle ID to the payload."
        }
    }
}
