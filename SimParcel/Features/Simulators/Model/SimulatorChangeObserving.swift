import Foundation

protocol SimulatorChangeObserving: Sendable {
    /// Yields after a device starts or stops; ends when iteration stops.
    func changes() -> AsyncStream<Void>
}
