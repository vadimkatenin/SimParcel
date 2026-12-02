import Foundation

protocol SimulatorServicing: Sendable {
    func deviceInventory() async -> SimulatorDeviceSet.Inventory
    func simulatorApplication() async throws -> SimulatorApplication
    func bootIfNeeded(_ device: SimulatorDevice) async throws
    func show(_ device: SimulatorDevice) async throws
    func shutdown(_ device: SimulatorDevice) async throws
    func send(_ item: QueueItem, to device: SimulatorDevice) async throws
}

extension SimulatorServicing {
    /// Loads the ordinary devices even if this Xcode installation has no Canvas device set.
    func availableDevices() async throws -> [SimulatorDevice] {
        let inventory = await deviceInventory()
        return try inventory.standard.get() + ((try? inventory.previews.get()) ?? [])
    }
}

protocol SimulatorCommandRunning: Sendable {
    func output(_ executable: String, _ arguments: [String]) async throws -> Data
}
