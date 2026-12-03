import AppKit
import SwiftUI

@MainActor
final class SimulatorStatusItem: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var makePanel: ((UUID) -> NSViewController)?
    private var panelPresentationID: UUID?
    private var localEventMonitor: Any?
    private var outsideClickMonitor: Any?
    private var followTask: Task<Void, Never>?

    private static let mouseDownEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private static let escapeKeyCode: UInt16 = 53

    var isInstalled: Bool {
        item?.button != nil && item?.isVisible == true
    }

    /// Builds a new panel on each open, so polling stops when it closes.
    /// While visible, follows device changes to show the running count.
    func setVisible(
        _ isVisible: Bool,
        model: AppModel,
        openMainWindow: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) {
        if !isVisible {
            panelPresentationID = nil
            popover.performClose(nil)
            removeEventMonitors()
            followTask?.cancel()
            followTask = nil
            if let item {
                NSStatusBar.system.removeStatusItem(item)
                self.item = nil
            }

            makePanel = nil
            return
        }

        guard item == nil else {
            return
        }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = NSImage(named: "MenuBarIcon")
        icon?.isTemplate = true
        icon?.accessibilityDescription = String(localized: "simulators.management.title")
        statusItem.button?.image = icon
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        item = statusItem
        showRunningCount(of: model, in: statusItem)
        followTask = Task { [weak model] in
            await model?.followSimulatorChanges()
        }

        makePanel = { [weak self] presentationID in
            let panel = RunningSimulatorsView(
                onOpenWindow: {
                    self?.closeAndRun(openMainWindow)
                },
                onOpenSettings: {
                    self?.closeAndRun(openSettings)
                },
                onDismiss: { [weak self] in
                    guard let self, panelPresentationID == presentationID else {
                        return
                    }

                    popover.performClose(nil)
                }
            )
            .environment(model)

            let hostingController = NSHostingController(rootView: panel)
            hostingController.sizingOptions = .preferredContentSize
            return hostingController
        }

        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
    }

    func popoverDidShow(_ notification: Notification) {
        removeEventMonitors()
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.mouseDownEvents.union(.keyDown)) { [weak self] event in
            guard let self else {
                return event
            }

            return handleLocalEvent(event)
        }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.mouseDownEvents) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.popover.performClose(nil)
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        panelPresentationID = nil
        removeEventMonitors()
        item?.button?.highlight(false)
        popover.contentViewController = nil
    }

    @objc
    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item?.button, button.window != nil, let makePanel {
            let presentationID = UUID()
            panelPresentationID = presentationID
            let panel = makePanel(presentationID)
            popover.contentViewController = panel
            popover.contentSize = panel.view.fittingSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

            if let window = popover.contentViewController?.view.window {
                window.collectionBehavior = window.collectionBehavior
                    .subtracting([.primary, .auxiliary])
                    .union(.canJoinAllApplications)
                window.makeKey()
            }

            button.highlight(true)
        }
    }

    private func showRunningCount(of model: AppModel, in statusItem: NSStatusItem) {
        let itemID = ObjectIdentifier(statusItem)
        let count = withObservationTracking {
            model.managedRunningDevices.count
        } onChange: { [weak self, weak model] in
            Task { @MainActor in
                guard let self, let model, let item = self.item, ObjectIdentifier(item) == itemID else {
                    return
                }

                self.showRunningCount(of: model, in: item)
            }
        }

        let title = String(localized: "simulators.management.title")
        let label = count > 0
            ? String(format: String(localized: "simulators.management.menuBarRunningLabel"), title, count)
            : title
        statusItem.button?.title = count > 0 ? count.formatted() : ""
        statusItem.button?.imagePosition = count > 0 ? .imageLeading : .imageOnly
        statusItem.button?.setAccessibilityLabel(label)
        statusItem.button?.toolTip = label
    }

    private func closeAndRun(_ action: @escaping () -> Void) {
        popover.performClose(nil)
        Task { @MainActor in
            action()
        }
    }

    private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
        let targetsStatusItem = event.window === item?.button?.window
        let popoverWindow = popover.contentViewController?.view.window
        let targetsPopover = event.window === popoverWindow || event.window?.sheetParent === popoverWindow
        if event.type == .keyDown {
            guard event.keyCode == Self.escapeKeyCode, targetsStatusItem || targetsPopover else {
                return event
            }

            popover.performClose(nil)
            return nil
        }

        if !targetsStatusItem, !targetsPopover {
            popover.performClose(nil)
        }

        return event
    }

    private func removeEventMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }

        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }
}
