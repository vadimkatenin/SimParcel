import Foundation

struct SimulatorRuntimeGroup: Identifiable, Hashable, Sendable {
    let runtime: SimulatorRuntime
    let devices: [SimulatorDevice]

    var id: SimulatorRuntime {
        runtime
    }
}
