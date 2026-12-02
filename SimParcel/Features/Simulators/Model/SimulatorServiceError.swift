import Foundation

enum SimulatorServiceError: LocalizedError {
    case commandFailed(String)
    case invalidResponse
    case canvasDeviceUnavailable
    case canvasManagedByXcode
    case applicationMissing(String)
    case appearanceUnsupported

    var errorDescription: String? {
        switch self {
        case .commandFailed(let message):
            message
        case .invalidResponse:
            String(localized: "simulators.invalidResponseError")
        case .canvasDeviceUnavailable:
            String(localized: "simulators.canvas.unavailableError")
        case .canvasManagedByXcode:
            String(localized: "simulators.canvas.managedHint")
        case .applicationMissing(let path):
            String(format: String(localized: "simulators.applicationMissingError"), path)
        case .appearanceUnsupported:
            String(localized: "simulators.appearanceUnsupportedError")
        }
    }
}
