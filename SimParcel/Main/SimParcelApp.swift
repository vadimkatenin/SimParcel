import Sparkle
import SwiftUI

@main
struct SimParcelApp: App {
    @Environment(\.openWindow) private var openWindow
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @AppStorage(AppPreferenceKey.showsMenuBarItem) private var showsMenuBarItem = true
    @State private var model = AppModel()
    @State private var statusItem = SimulatorStatusItem()

    /// Checks the appcast in Info.plist (`SUFeedURL`) once a day and on demand.
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    var body: some Scene {
        Window("SimParcel", id: "main") {
            ContentView()
                .modifier(SimulatorStatusInstallation(statusItem: statusItem, isVisible: showsMenuBarItem))
                .environment(model)
                .onAppear { [weak model] in
                    appDelegate.model = model
                }
        }
        .defaultSize(width: 640, height: 580)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updaterController.updater)
            }

            CommandGroup(replacing: .appSettings) {
                Button("settings.menuItem") { [weak model] in
                    model?.showSettings()
                    openWindow(id: "main")
                }
                .keyboardShortcut(",")
            }

            CommandGroup(replacing: .newItem) {
                Button("queue.chooseFilesButton") {
                    model.isFilePickerPresented = true
                }
                .keyboardShortcut("o")
                .disabled(model.isSending)

                Button("queue.addLinkButton") {
                    model.isLinkPromptPresented = true
                }
                .keyboardShortcut("l")
                .disabled(model.isSending)
            }
        }
    }
}

private struct SimulatorStatusInstallation: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    let statusItem: SimulatorStatusItem
    let isVisible: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: isVisible, initial: true) { [weak statusItem, weak model] _, visible in
                guard let model else {
                    return
                }

                statusItem?.setVisible(
                    visible,
                    model: model,
                    openMainWindow: {
                        NSApp.activate()
                        openWindow(id: "main")
                    },
                    openSettings: { [weak model] in
                        model?.showSettings()
                        NSApp.activate()
                        openWindow(id: "main")
                    }
                )
            }
    }
}

/// "Check for Updates…" in the app menu, disabled while Sparkle is already checking.
private struct CheckForUpdatesButton: View {
    @State private var checker: UpdateChecker

    init(updater: SPUUpdater) {
        _checker = State(initialValue: UpdateChecker(updater: updater))
    }

    var body: some View {
        Button("Check for Updates…") {
            checker.updater.checkForUpdates()
        }
        .disabled(!checker.canCheckForUpdates)
    }
}

@MainActor
@Observable
private final class UpdateChecker {
    let updater: SPUUpdater
    private(set) var canCheckForUpdates = false
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init(updater: SPUUpdater) {
        self.updater = updater
        canCheckForUpdates = updater.canCheckForUpdates
        observation = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor in
                self?.canCheckForUpdates = canCheck
            }
        }
    }
}
