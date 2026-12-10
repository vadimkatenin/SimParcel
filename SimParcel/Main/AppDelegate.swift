import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private let statusItem = SimulatorStatusItem()
    private let preferences = UserDefaults.standard
    private var preferenceObserver: (any NSObjectProtocol)?
    var openMainWindowWithSwiftUI: (@MainActor @Sendable () -> Void)?

    private var hidesDockIconWhenClosed: Bool {
        preferences.bool(forKey: AppPreferenceKey.hidesDockIcon) && statusItem.isInstalled
    }

    /// Installs the menu bar item even when macOS launches without a window.
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let application = notification.object as? NSApplication else {
            return
        }

        preferences.register(defaults: [AppPreferenceKey.showsMenuBarItem: true])
        preferenceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: preferences,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.applyIconPreferences()
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidBecomeMain(_:)),
            name: NSWindow.didBecomeMainNotification,
            object: nil
        )

        applyIconPreferences(in: application)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if hidesDockIconWhenClosed {
            sender.setActivationPolicy(.accessory)
        }

        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let preferenceObserver {
            NotificationCenter.default.removeObserver(preferenceObserver)
        }

        NotificationCenter.default.removeObserver(self)
        model.discardClipboardFiles()
    }

    private func applyIconPreferences(in application: NSApplication = .shared) {
        let showsMenuBarItem = preferences.bool(forKey: AppPreferenceKey.showsMenuBarItem)
        guard showsMenuBarItem || showDockIcon(in: application) else {
            return
        }

        statusItem.setVisible(
            showsMenuBarItem,
            model: model,
            openMainWindow: { [weak self] in
                self?.openMainWindow(showingSettings: false)
            },
            openSettings: { [weak self] in
                self?.openMainWindow(showingSettings: true)
            }
        )

        let hasOpenWindow = application.windows.contains { window in
            window.canBecomeMain && (window.isVisible || window.isMiniaturized)
        }

        if hidesDockIconWhenClosed, !hasOpenWindow {
            application.setActivationPolicy(.accessory)
        } else {
            showDockIcon(in: application)
        }
    }

    @objc
    private func windowDidBecomeMain(_ notification: Notification) {
        showDockIcon()
    }

    private func openMainWindow(showingSettings: Bool) {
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
                    self?.model.showSettings()
                }

                if error != nil, let openWindow = self?.openMainWindowWithSwiftUI {
                    openWindow()
                    self?.showDockIcon()
                    NSApp.activate()
                }
            }
        }
    }

    @discardableResult
    private func showDockIcon(in application: NSApplication = .shared) -> Bool {
        application.activationPolicy() == .regular || application.setActivationPolicy(.regular)
    }
}
