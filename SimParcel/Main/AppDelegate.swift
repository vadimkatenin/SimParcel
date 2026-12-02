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

    /// Restores the Dock icon and the standard application menus.
    @discardableResult
    func showDockIcon(in application: NSApplication = .shared) -> Bool {
        application.activationPolicy() == .regular || application.setActivationPolicy(.regular)
    }
}
