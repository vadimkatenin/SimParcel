import Foundation

enum SimulatorList {
    /// Platforms whose simulators have a Photos library that `simctl addmedia` can write to.
    static let supportedPlatforms: Set<String> = ["iOS"]

    /// Decodes the output of `simctl list devices available --json`.
    static func parse(_ data: Data, deviceSet: SimulatorDeviceSet = .standard) throws -> [SimulatorDevice] {
        let response = try JSONDecoder().decode(Response.self, from: data)

        return response.devices.flatMap { identifier, devices -> [SimulatorDevice] in
            guard let runtime = SimulatorRuntime(identifier: identifier),
                  supportedPlatforms.contains(runtime.platform) else {
                return []
            }

            return devices.map { device in
                SimulatorDevice(
                    id: device.udid,
                    name: device.name,
                    runtime: runtime,
                    isBooted: device.state == "Booted",
                    dataPath: device.dataPath,
                    deviceSet: deviceSet,
                    isShutdown: device.state == "Shutdown",
                    lastUsedAt: device.lastUsedAt.flatMap(lastUsedDate) ?? device.lastBootedAt.flatMap(lastUsedDate)
                )
            }
        }
    }

    /// Groups devices by runtime, newest runtime first. Running devices come first within a group.
    static func grouped(_ devices: [SimulatorDevice]) -> [SimulatorRuntimeGroup] {
        Dictionary(grouping: devices, by: \.runtime)
            .map { runtime, devices in
                SimulatorRuntimeGroup(
                    runtime: runtime,
                    devices: devices.sorted {
                        if $0.isBooted != $1.isBooted {
                            return $0.isBooted
                        }

                        let nameOrder = $0.name.localizedStandardCompare($1.name)
                        return nameOrder == .orderedSame ? $0.id < $1.id : nameOrder == .orderedAscending
                    }
                )
            }
            .sorted { $0.runtime > $1.runtime }
    }

    /// Running devices across all runtimes, newest runtime first.
    static func runningDevices(in devices: [SimulatorDevice]) -> [SimulatorDevice] {
        grouped(devices).flatMap(\.devices).filter(\.isBooted)
    }

    /// The remaining picker sections exclude devices already shown under Running.
    static func shutdownGroups(in devices: [SimulatorDevice]) -> [SimulatorRuntimeGroup] {
        grouped(devices.filter { !$0.isBooted })
    }

    /// The device to select when nothing valid is selected: a running one, otherwise one from the newest runtime.
    static func preferredDevice(in devices: [SimulatorDevice]) -> SimulatorDevice? {
        let groups = grouped(devices)
        return groups.lazy.flatMap(\.devices).first(where: \.isBooted) ?? groups.first?.devices.first
    }

    private static func lastUsedDate(_ value: String) -> Date? {
        (try? Date.ISO8601FormatStyle().parse(value))
            ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
    }

    private struct Response: Decodable {
        let devices: [String: [Device]]
    }

    private struct Device: Decodable {
        let udid: String
        let name: String
        let state: String
        let dataPath: String?
        let lastUsedAt: String?
        let lastBootedAt: String?
    }
}
