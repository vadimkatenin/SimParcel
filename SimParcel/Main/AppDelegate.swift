import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    weak var statusItem: SimulatorStatusItem?
    var hidesDockIconWhenClosed = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if hidesDockIconWhenClosed, statusItem?.isInstalled == true {
            sender.setActivationPolicy(.accessory)
        }

        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showDockIcon(in: sender)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.discardClipboardFiles()
    }

    /// Requests a foreground reopen before changing the active page.
    func openMainWindow(showingSettings: Bool, onFailure: @escaping @MainActor @Sendable () -> Void) {
        showDockIcon()

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { [weak self] _, error in
            guard showingSettings || error != nil else {
                return
            }

            Task { @MainActor [weak self] in
                if showingSettings {
                    self?.model?.showSettings()
                }

                if error != nil {
                    NSApp.activate()
                    onFailure()
                }
            }
        }
    }

    /// Restores the Dock icon and the standard application menus.
    @discardableResult
    func showDockIcon(in application: NSApplication = .shared) -> Bool {
        application.activationPolicy() == .regular || application.setActivationPolicy(.regular)
    }
}
