import Foundation

enum SimulatorDeviceSet: String, Hashable, Sendable {
    struct Inventory: Sendable {
        let standard: Result<[SimulatorDevice], Error>
        let previews: Result<[SimulatorDevice], Error>
    }

    case standard
    case previews

    func arguments(for command: [String]) -> [String] {
        (self == .previews ? ["--set", "previews"] : []) + command
    }
}
