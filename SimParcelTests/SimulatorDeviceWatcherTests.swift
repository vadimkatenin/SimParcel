import Foundation
import Testing

struct SimulatorDeviceWatcherTests {
    @Test(.timeLimit(.minutes(1)))
    func reportsDeviceSetCreatedAfterWatchingStarts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        let deviceSet = root.appendingPathComponent("Previews/Simulator Devices", isDirectory: true)
        var changes = SimulatorDeviceWatcher(folders: [deviceSet]).changes().makeAsyncIterator()
        let device = deviceSet.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try Data().write(to: device.appendingPathComponent("device.plist"))

        #expect(await changes.next() != nil)
    }
}
