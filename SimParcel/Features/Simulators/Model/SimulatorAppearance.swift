import Foundation

/// Values match `simctl ui <device> appearance`.
enum SimulatorAppearance: String, Sendable {
    case light
    case dark

    var toggled: SimulatorAppearance {
        self == .dark ? .light : .dark
    }
}
