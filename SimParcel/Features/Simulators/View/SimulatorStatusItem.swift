import AppKit
import SwiftUI

@MainActor
final class SimulatorStatusItem: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var makePanel: (() -> NSViewController)?
    private var localEventMonitor: Any?
    private var outsideClickMonitor: Any?

    private static let mouseDownEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private static let escapeKeyCode: UInt16 = 53

    /// Builds a new panel on each open, so polling stops when it closes.
    func setVisible(
        _ isVisible: Bool,
        model: AppModel,
        openMainWindow: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) {
        if !isVisible {
            popover.performClose(nil)
            removeEventMonitors()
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

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let title = String(localized: "simulators.management.title")
        let icon = NSImage(named: "MenuBarIcon")
        icon?.isTemplate = true
        icon?.accessibilityDescription = title
        statusItem.button?.image = icon
        statusItem.button?.setAccessibilityLabel(title)
        statusItem.button?.toolTip = title
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        item = statusItem

        makePanel = { [weak self] in
            let panel = RunningSimulatorsView(
                onOpenWindow: {
                    self?.closeAndRun(openMainWindow)
                },
                onOpenSettings: {
                    self?.closeAndRun(openSettings)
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
        removeEventMonitors()
        item?.button?.highlight(false)
        popover.contentViewController = nil
    }

    @objc
    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item?.button, button.window != nil, let makePanel {
            let panel = makePanel()
            popover.contentViewController = panel
            popover.contentSize = panel.view.fittingSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            button.highlight(true)
        }
    }

    private func closeAndRun(_ action: @escaping () -> Void) {
        popover.performClose(nil)
        Task { @MainActor in
            action()
        }
    }

    private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
        let targetsStatusItem = event.window === item?.button?.window
        let targetsPopover = event.window === popover.contentViewController?.view.window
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
