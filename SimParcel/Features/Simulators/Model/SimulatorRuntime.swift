import Foundation

struct SimulatorRuntime: Hashable, Comparable, Sendable {
    let platform: String
    let version: [Int]

    init(platform: String, version: [Int]) {
        self.platform = platform
        self.version = version
    }

    /// Parses the version before an optional model suffix, as in `iOS-27-2-iPhone19-4`.
    init?(identifier: String) {
        let prefix = "com.apple.CoreSimulator.SimRuntime."
        guard identifier.hasPrefix(prefix) else {
            return nil
        }

        let components = identifier.dropFirst(prefix.count).split(separator: "-")

        let version = components.dropFirst()
            .map { Int($0) }
            .prefix { $0 != nil }
            .compactMap { $0 }

        guard let platform = components.first, !version.isEmpty else {
            return nil
        }

        self.init(platform: String(platform), version: version)
    }

    var name: String {
        version.isEmpty ? platform : "\(platform) \(version.map(String.init).joined(separator: "."))"
    }

    static func < (lhs: SimulatorRuntime, rhs: SimulatorRuntime) -> Bool {
        if lhs.platform != rhs.platform {
            return lhs.platform < rhs.platform
        }

        return lhs.version.lexicographicallyPrecedes(rhs.version)
    }
}
