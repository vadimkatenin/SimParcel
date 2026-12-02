import Foundation

@MainActor
protocol LaunchHistoryStoring: AnyObject {
    /// Compared with `AppModel.whatsNewID`.
    var seenWhatsNewID: String { get set }
    /// The menu bar and login preferences were already offered.
    var hasCompletedSetup: Bool { get set }
    /// Inferred from a simulator selection saved by an earlier release.
    var hasUsedEarlierVersion: Bool { get }
}

extension UserDefaults: LaunchHistoryStoring {
    var seenWhatsNewID: String {
        get {
            string(forKey: "seenWhatsNewID") ?? ""
        }
        set {
            set(newValue, forKey: "seenWhatsNewID")
        }
    }

    var hasCompletedSetup: Bool {
        get {
            bool(forKey: "hasCompletedSetup")
        }
        set {
            set(newValue, forKey: "hasCompletedSetup")
        }
    }

    var hasUsedEarlierVersion: Bool {
        object(forKey: "selectedSimulatorID") != nil
    }
}
