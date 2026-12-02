import Foundation

struct SimulatorDevice: Identifiable, Hashable, Sendable {
    let udid: String
    let name: String
    let runtime: SimulatorRuntime
    let isBooted: Bool
    let isShutdown: Bool
    let lastUsedAt: Date?
    let dataPath: String?
    let deviceSet: SimulatorDeviceSet

    init(
        id: String,
        name: String,
        runtime: SimulatorRuntime,
        isBooted: Bool,
        dataPath: String?,
        deviceSet: SimulatorDeviceSet = .standard,
        isShutdown: Bool? = nil,
        lastUsedAt: Date? = nil
    ) {
        self.udid = id
        self.name = name
        self.runtime = runtime
        self.isBooted = isBooted
        self.isShutdown = isShutdown ?? !isBooted
        self.lastUsedAt = lastUsedAt
        self.dataPath = dataPath
        self.deviceSet = deviceSet
    }

    // Preserve existing saved simulator selections; preview IDs belong to a separate set.
    var id: String {
        deviceSet == .previews ? "previews:\(udid)" : udid
    }

    var label: String {
        "\(name) · \(runtime.name)" + (deviceSet == .previews ? " · \(udid.suffix(6))" : "")
    }

    var symbolName: String {
        name.localizedCaseInsensitiveContains("iPad") ? "ipad" : "iphone"
    }
}
