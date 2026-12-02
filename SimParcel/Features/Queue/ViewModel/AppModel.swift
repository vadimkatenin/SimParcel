import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Status: Equatable {
        case idle
        case info(String, detail: String? = nil)
        case working(String)
        case success(String)
        case failure(String, detail: String? = nil)
    }

    enum MainPage: Hashable {
        case settings
        /// First launch on this Mac.
        case welcome
        /// First launch of a new release for an existing user.
        case whatsNew
    }

    enum SimulatorManagementError: LocalizedError {
        case listing(SimulatorDeviceSet, Error)
        case shutdown([String])

        var errorDescription: String? {
            switch self {
            case .listing(.standard, _):
                String(localized: "simulators.management.listError")
            case .listing(.previews, _):
                String(localized: "simulators.management.canvasListError")
            case .shutdown:
                String(localized: "simulators.management.shutdownError")
            }
        }

        var failureReason: String? {
            switch self {
            case .listing(_, let error):
                error.localizedDescription
            case .shutdown(let failures):
                failures.joined(separator: "\n")
            }
        }
    }

    /// Selection value that sends items to every running simulator.
    static let allRunningID = "all-running"
    static let allPreviewsID = "all-previews"
    /// Change it to show What's New again to existing users.
    static let whatsNewID = "menu-bar-simulators"

    private(set) var devices: [SimulatorDevice] = []
    private(set) var simulatorApplication: SimulatorApplication?
    private(set) var items: [QueueItem] = []
    private(set) var isRefreshing = false
    private(set) var isSending = false
    private(set) var isShuttingDown = false
    private(set) var workingSimulatorID: SimulatorDevice.ID?
    private(set) var stoppingSimulatorIDs: Set<SimulatorDevice.ID> = []
    private(set) var simulatorPanelStatus: Status = .idle
    /// The panel row that `simulatorPanelStatus` describes.
    private(set) var simulatorPanelStatusDeviceID: SimulatorDevice.ID?
    private(set) var hasLoadedRunningSimulators = false
    /// Set while the erase confirmation shows.
    private(set) var deviceToErase: SimulatorDevice?
    /// Increases each time a row action writes to the clipboard.
    private(set) var clipboardWriteCount = 0
    private(set) var simulatorShutdownError: SimulatorManagementError?
    private(set) var sendingItemID: QueueItem.ID?
    private(set) var completedSteps = 0
    private(set) var totalSteps = 0
    private(set) var status: Status = .idle
    var isFilePickerPresented = false
    var isLinkPromptPresented = false
    private(set) var presentedPage: MainPage?
    private(set) var asksForPreferences: Bool

    private let simulatorService: any SimulatorServicing
    private let selectionStore: any SimulatorSelectionStoring
    private let launchHistory: any LaunchHistoryStoring
    private let changeObserver: any SimulatorChangeObserving
    private let clipboardWriter: any ClipboardWriting
    private let clipboardDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("SimParcel-Clipboard-\(UUID().uuidString)", isDirectory: true)
    private var pendingQueueAdditions = 0
    private var inventoryErrors: [SimulatorDeviceSet: SimulatorManagementError] = [:]
    private var lastKnownStandardDevices: [SimulatorDevice] = []
    private var lastKnownCanvasDevices: [SimulatorDevice] = []
    @ObservationIgnored private var inventoryRevision = 0
    @ObservationIgnored private var simulatorPollTask: Task<Void, Never>?
    @ObservationIgnored private var isPollRequested = false
    private static let preferredPanelDeviceCount = 5

    var selectedDeviceID: String {
        didSet {
            selectionStore.selectedSimulatorID = selectedDeviceID
        }
    }

    var shutdownRuntimeGroups: [SimulatorRuntimeGroup] {
        SimulatorList.shutdownGroups(in: devices.filter { $0.deviceSet == .standard })
    }

    var runningDevices: [SimulatorDevice] {
        SimulatorList.runningDevices(in: devices.filter { $0.deviceSet == .standard })
    }

    var bootedCanvasDevices: [SimulatorDevice] {
        SimulatorList.runningDevices(in: devices.filter { $0.deviceSet == .previews })
    }

    var managedRunningDevices: [SimulatorDevice] {
        SimulatorList.runningDevices(in: lastKnownStandardDevices + lastKnownCanvasDevices)
    }

    var recentlyOpenedSimulators: [SimulatorDevice] {
        let availableSlots = Self.preferredPanelDeviceCount - managedRunningDevices.count
        guard availableSlots > 0 else {
            return []
        }

        let candidates = lastKnownStandardDevices.compactMap { device -> (device: SimulatorDevice, lastUsed: Date)? in
            guard device.deviceSet == .standard, device.isShutdown, let lastUsed = device.lastUsedAt else {
                return nil
            }

            return (device, lastUsed)
        }

        return candidates.sorted {
            $0.lastUsed == $1.lastUsed ? $0.device.id < $1.device.id : $0.lastUsed > $1.lastUsed
        }
        .prefix(availableSlots)
        .map(\.device)
    }

    var canQuitAllSimulators: Bool {
        !isBusy && inventoryErrors.isEmpty && !managedRunningDevices.isEmpty
    }

    var runningSimulatorListErrors: [SimulatorManagementError] {
        [SimulatorDeviceSet.standard, .previews].compactMap { inventoryErrors[$0] }
    }

    var isAllPreviewsSelected: Bool {
        selectedDeviceID == Self.allPreviewsID
    }

    var isCanvasDestinationSelected: Bool {
        isAllPreviewsSelected || selectedDeviceID.hasPrefix("previews:")
    }

    var isBroadcastSelected: Bool {
        isAllRunningSelected || isAllPreviewsSelected
    }

    var canShowSelectedDevice: Bool {
        selectedDevice?.deviceSet == .standard && !isBusy
    }

    var isAllRunningSelected: Bool {
        selectedDeviceID == Self.allRunningID
    }

    var selectedDevice: SimulatorDevice? {
        devices.first { $0.id == selectedDeviceID }
    }

    var showSimulatorTitle: String {
        if selectedDevice?.isBooted == false {
            return String(localized: "simulators.runButton")
        }

        return simulatorApplication?.showTitle ?? String(localized: "simulators.showButton")
    }

    var showSimulatorHelp: String {
        if isCanvasDestinationSelected {
            return String(localized: "simulators.canvas.managedHint")
        }

        if selectedDevice?.isBooted == false {
            return String(localized: "simulators.startHint")
        }

        return simulatorApplication?.showHelp ?? String(localized: "simulators.selectionHint")
    }

    /// The simulators that the next send goes to.
    var targets: [SimulatorDevice] {
        if isAllRunningSelected {
            return runningDevices
        }

        if isAllPreviewsSelected {
            return bootedCanvasDevices
        }

        return selectedDevice.map { [$0] } ?? []
    }

    var isIntroductionPresented: Bool {
        presentedPage == .welcome || presentedPage == .whatsNew
    }

    var isBusy: Bool {
        isRefreshing || isSending || isShuttingDown || workingSimulatorID != nil
    }

    var canSend: Bool {
        !items.isEmpty && !targets.isEmpty && !isBusy && pendingQueueAdditions == 0
    }

    var failedCount: Int {
        items.filter { $0.failure != nil }.count
    }

    var targetStateText: String {
        if isBroadcastSelected {
            let running = targets
            guard !running.isEmpty else {
                return isAllPreviewsSelected
                    ? String(localized: "simulators.canvas.emptyState")
                    : String(localized: "simulators.emptyRunningState")
            }

            let format = isAllPreviewsSelected
                ? String(localized: "simulators.canvas.broadcastState")
                : String(localized: "simulators.broadcastState")

            return String(format: format, running.count, running.map(\.name).joined(separator: ", "))
        }

        guard let device = selectedDevice else {
            return isCanvasDestinationSelected
                ? String(localized: "simulators.canvas.unavailableState")
                : String(localized: "simulators.selectionPlaceholder")
        }

        let format: String
        if !device.isBooted {
            format = String(localized: "simulators.stoppedState")
        } else if device.deviceSet == .previews {
            format = String(localized: "simulators.canvas.targetState")
        } else {
            format = String(localized: "simulators.runningState")
        }

        return String(format: format, device.runtime.name)
    }

    var sendTitle: String {
        let count = targets.count
        let isCanvas = isCanvasDestinationSelected
        if isBroadcastSelected && count > 1 {
            let format = isCanvas
                ? String(localized: "simulators.canvas.sendManyButton")
                : String(localized: "simulators.sendManyButton")

            return String(format: format, count)
        }

        return isCanvas
            ? String(localized: "simulators.canvas.sendButton")
            : String(localized: "simulators.sendButton")
    }

    var idleStatusMessage: String {
        if targets.isEmpty && (isBroadcastSelected || isCanvasDestinationSelected) {
            return isCanvasDestinationSelected
                ? String(localized: "simulators.canvas.startHint")
                : String(localized: "simulators.emptyTargetHint")
        }

        switch items.count {
        case 0:
            return String(localized: "queue.emptyStatus")
        case 1:
            return String(localized: "queue.readyItemStatus")
        default:
            return String(format: String(localized: "queue.readyItemsStatus"), items.count)
        }
    }

    init(
        simulatorService: any SimulatorServicing = SimulatorService(),
        selectionStore: any SimulatorSelectionStoring = UserDefaults.standard,
        launchHistory: any LaunchHistoryStoring = UserDefaults.standard,
        changeObserver: any SimulatorChangeObserving = SimulatorDeviceWatcher(),
        clipboardWriter: any ClipboardWriting = SystemClipboard()
    ) {
        self.simulatorService = simulatorService
        self.selectionStore = selectionStore
        self.launchHistory = launchHistory
        self.changeObserver = changeObserver
        self.clipboardWriter = clipboardWriter
        selectedDeviceID = selectionStore.selectedSimulatorID
        asksForPreferences = !launchHistory.hasCompletedSetup
        let startedWelcome = launchHistory.seenWhatsNewID == Self.whatsNewID
        if !launchHistory.hasCompletedSetup && (!launchHistory.hasUsedEarlierVersion || startedWelcome) {
            presentedPage = .welcome
            launchHistory.seenWhatsNewID = Self.whatsNewID
        } else if launchHistory.seenWhatsNewID != Self.whatsNewID {
            presentedPage = .whatsNew
        }
    }

    /// Ignored while Welcome or What's New is showing.
    func showSettings() {
        guard !isIntroductionPresented else {
            return
        }

        presentedPage = .settings
    }

    func toggleSettings() {
        if presentedPage == .settings {
            closePage()
        } else {
            showSettings()
        }
    }

    /// Closing Welcome or What's New marks it and the preferences step as seen.
    func closePage() {
        if isIntroductionPresented {
            launchHistory.seenWhatsNewID = Self.whatsNewID
            launchHistory.hasCompletedSetup = true
            asksForPreferences = false
        }

        presentedPage = nil
    }

    /// Starting, receiving the clipboard, or shutting down.
    func isWorking(on device: SimulatorDevice) -> Bool {
        workingSimulatorID == device.id || stoppingSimulatorIDs.contains(device.id)
    }

    /// Keeps live inventory errors.
    func clearSimulatorPanelFeedback() {
        simulatorPanelStatus = .idle
        simulatorPanelStatusDeviceID = nil
        simulatorShutdownError = nil
        deviceToErase = nil
    }

    func refreshDevices(preservingStatus: Bool = false) async {
        guard !isRefreshing, !isShuttingDown, workingSimulatorID == nil else {
            return
        }

        isRefreshing = true
        inventoryRevision += 1
        if !preservingStatus, failedCount == 0, case .failure = status {
            status = .idle
        }

        let statusAtStart = status
        defer {
            isRefreshing = false
            startPendingSimulatorPoll()
        }

        do {
            simulatorApplication = try? await simulatorService.simulatorApplication()
            let inventory = await simulatorService.deviceInventory()
            try Task.checkCancellation()
            updateDeviceInventory(inventory)
            _ = try inventory.standard.get()
            repairSelectedDevice()

            guard status == statusAtStart else {
                return
            }

            if devices.isEmpty {
                status = .failure(String(localized: "simulators.emptyError"))
            } else if !preservingStatus, case .failure = status, failedCount == 0 {
                status = .idle
            }
        } catch is CancellationError {
            return
        } catch {
            if status == statusAtStart {
                status = .failure("Could not list simulators: \(error.localizedDescription)")
            }
        }
    }

    /// Allows a current row to shut down even when another device set cannot be read.
    func canShutDownSimulator(_ device: SimulatorDevice) -> Bool {
        !isBusy && device.isBooted && inventoryErrors[device.deviceSet] == nil
    }

    /// Indicates whether a panel row can start its target or send clipboard content to it.
    func canUseSimulator(_ device: SimulatorDevice) -> Bool {
        !isBusy && inventoryErrors[device.deviceSet] == nil
            && (device.isBooted || (device.deviceSet == .standard && device.isShutdown))
    }

    /// Queues an inventory read that can finish after its caller is cancelled.
    func pollSimulators() async {
        guard !Task.isCancelled else {
            return
        }

        isPollRequested = true
        await startPendingSimulatorPoll()?.value
    }

    /// Refreshes immediately and follows external device changes until the management panel closes.
    func monitorRunningSimulators() async {
        let clock = ContinuousClock()
        while !Task.isCancelled {
            await pollSimulators()

            do {
                try await clock.sleep(for: .seconds(3))
            } catch {
                return
            }
        }
    }

    /// Runs until the task is cancelled.
    func followSimulatorChanges() async {
        let changes = changeObserver.changes()
        await pollSimulators()
        for await _ in changes {
            await pollSimulators()
        }
    }

    /// Shuts down the selected device, or the current set of running iOS devices when no device is supplied.
    func shutdownSimulators(_ device: SimulatorDevice? = nil) async {
        guard device.map(canShutDownSimulator) ?? canQuitAllSimulators else {
            return
        }

        isShuttingDown = true
        stoppingSimulatorIDs = Set(device.map { [$0.id] } ?? managedRunningDevices.map(\.id))
        simulatorShutdownError = nil
        simulatorPanelStatus = .idle
        simulatorPanelStatusDeviceID = nil
        defer {
            isShuttingDown = false
            stoppingSimulatorIDs = []
            startPendingSimulatorPoll()
        }

        await refreshRunningSimulators()
        guard !Task.isCancelled, device.map({ inventoryErrors[$0.deviceSet] == nil }) ?? inventoryErrors.isEmpty else {
            return
        }

        let targets = managedRunningDevices.filter { device == nil || $0.id == device?.id }
        stoppingSimulatorIDs = Set(targets.map(\.id))
        var failures: [SimulatorDevice.ID: String] = [:]

        for target in targets {
            do {
                try await simulatorService.shutdown(target)
            } catch {
                failures[target.id] = error.localizedDescription
            }
        }

        await refreshRunningSimulators()
        let stillRunning = Set(managedRunningDevices.map(\.id))
        let messages = targets.compactMap { target -> String? in
            let reason = failures[target.id]
            let wasVerified = inventoryErrors[target.deviceSet] == nil
            guard wasVerified ? stillRunning.contains(target.id) : reason != nil else {
                return nil
            }

            let label = "\(target.name) · \(target.runtime.name) · \(target.udid.suffix(6))"
            return reason.map { "\(label)\n\($0)" } ?? label
        }

        if !messages.isEmpty {
            simulatorShutdownError = .shutdown(messages)
        }
    }

    /// Returns whether the open command succeeded for this request.
    @discardableResult
    func openManagedSimulator(_ device: SimulatorDevice) async -> Bool {
        guard device.deviceSet == .standard else {
            return false
        }

        return await withManagedSimulator(device, failure: String(localized: "simulators.management.openDeviceError")) { current in
            try await simulatorService.show(current)
        }
    }

    func copyScreenshot(of device: SimulatorDevice) async {
        guard device.isBooted else {
            return
        }

        await withManagedSimulator(device, failure: String(localized: "simulators.management.screenshotFailure")) { current in
            let png = try await simulatorService.screenshot(of: current)
            clipboardWriter.copyImage(png: png)
            clipboardWriteCount += 1
            setPanelStatus(.success(String(localized: "simulators.management.screenshotCopied")), for: current)
        }
    }

    func toggleAppearance(of device: SimulatorDevice) async {
        guard device.isBooted, device.deviceSet == .standard else {
            return
        }

        await withManagedSimulator(device, failure: String(localized: "simulators.management.appearanceFailure")) { current in
            let appearance = try await simulatorService.toggleAppearance(of: current)
            let message = appearance == .dark
                ? String(localized: "simulators.management.darkAppearanceOn")
                : String(localized: "simulators.management.lightAppearanceOn")
            setPanelStatus(.success(message), for: current)
        }
    }

    func copyIdentifier(of device: SimulatorDevice) {
        clipboardWriter.copy(device.udid)
        clipboardWriteCount += 1
        simulatorShutdownError = nil
        setPanelStatus(.success(String(localized: "simulators.management.udidCopied")), for: device)
    }

    func requestErase(of device: SimulatorDevice) {
        guard device.deviceSet == .standard, canUseSimulator(device) else {
            return
        }

        deviceToErase = device
    }

    func cancelErase() {
        deviceToErase = nil
    }

    /// A running device is shut down first and started again afterwards.
    func eraseSimulator(_ device: SimulatorDevice) async {
        deviceToErase = nil
        guard device.deviceSet == .standard else {
            return
        }

        await withManagedSimulator(device, failure: String(localized: "simulators.management.eraseFailure")) { current in
            if current.isBooted {
                try await simulatorService.shutdown(current)
            }

            try await simulatorService.erase(current)
            if current.isBooted {
                try await simulatorService.show(current)
            }

            setPanelStatus(.success(String(localized: "simulators.management.erased")), for: current)
        }
    }

    /// Running devices only.
    func pasteClipboard(_ clipboard: ClipboardContents?, to device: SimulatorDevice) async {
        guard canUseSimulator(device), device.isBooted else {
            return
        }

        guard let clipboard else {
            simulatorShutdownError = nil
            setPanelStatus(.info(String(localized: "simulators.management.nothingToPaste")), for: device)
            return
        }

        await withManagedSimulator(device, failure: String(localized: "simulators.management.pasteFailure")) { current in
            guard current.isBooted else {
                setPanelStatus(.failure(String(localized: "simulators.management.deviceUnavailable"), detail: current.label), for: current)
                return
            }

            let items: [QueueItem]
            var stagedFile: URL?
            defer {
                if let stagedFile {
                    try? FileManager.default.removeItem(at: stagedFile.deletingLastPathComponent())
                }
            }

            switch clipboard {
            case .urls(let urls):
                let collection = await Task.detached(priority: .userInitiated) {
                    DroppedFiles.collect(from: urls)
                }.value
                items = QueueItem.merging(collection.supported, into: [])
            case .file(let name, let contents):
                let file = try await stageClipboardFile(named: name, contents: contents)
                stagedFile = file
                items = [QueueItem(url: file)]
            }

            guard !items.isEmpty else {
                setPanelStatus(.info(String(localized: "simulators.management.nothingToPaste")), for: current)
                return
            }

            var failures: [String] = []
            for item in items.sorted(by: { $0.kind.sendOrder < $1.kind.sendOrder }) {
                try Task.checkCancellation()
                do {
                    try await simulatorService.send(item, to: current)
                } catch {
                    failures.append("\(item.name): \(error.localizedDescription)")
                }
            }

            if failures.isEmpty {
                setPanelStatus(.success(Self.pasteSuccessMessage(for: Set(items.map(\.kind)))), for: current)
            } else {
                let detail = failures.joined(separator: "\n")
                setPanelStatus(.failure(String(localized: "simulators.management.pasteFailure"), detail: detail), for: current)
            }
        }
    }

    func add(_ urls: [URL]) async {
        guard !isSending, !urls.isEmpty else {
            return
        }

        pendingQueueAdditions += 1
        defer {
            pendingQueueAdditions -= 1
        }

        let (supported, skipped) = await Task.detached(priority: .userInitiated) {
            DroppedFiles.collect(from: urls)
        }.value

        items = QueueItem.merging(supported, into: items)

        if let summary = DroppedFiles.skippedSummary(skipped, addedAny: !supported.isEmpty) {
            status = supported.isEmpty
                ? .failure(summary.message, detail: summary.detail)
                : .info(summary.message, detail: summary.detail)
        } else {
            status = .idle
        }
    }

    /// Adds a typed web link or deep link, such as `https://example.com` or `myapp://settings`.
    func addLink(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty, !url.isFileURL else {
            status = .failure("“\(trimmed)” isn’t a valid link. Include a scheme, such as https:// or myapp://.")
            return
        }

        await add([url])
    }

    /// Snapshots clipboard data as a file so it can go through the regular send queue.
    func addClipboardFile(named name: String, contents: @escaping @Sendable () throws -> Data) async {
        guard !isSending else {
            return
        }

        pendingQueueAdditions += 1
        defer {
            pendingQueueAdditions -= 1
        }

        do {
            let file = try await stageClipboardFile(named: name, contents: contents)
            items = QueueItem.merging([file], into: items)
            status = .idle
        } catch {
            if !(error is CancellationError) {
                status = .failure(String(localized: "queue.pasteError"), detail: error.localizedDescription)
            }
        }
    }

    /// Provides feedback when the pasteboard has no queueable contents.
    func reportEmptyClipboard() {
        status = .info(String(localized: "queue.emptyClipboardStatus"))
    }

    /// Releases any staged clipboard data when the app terminates.
    func discardClipboardFiles() {
        try? FileManager.default.removeItem(at: clipboardDirectory)
    }

    func reportFilePickerError(_ error: Error) {
        status = .failure("Could not open files: \(error.localizedDescription)")
    }

    func remove(_ item: QueueItem) {
        guard !isSending else {
            return
        }

        removeQueuedItem(item)
        if items.isEmpty {
            status = .idle
        }
    }

    func removeAll() {
        guard !isSending else {
            return
        }

        items.forEach(discardClipboardCopy)
        items.removeAll()
        status = .idle
    }

    func sendAll() async {
        let targets = targets
        guard canSend else {
            return
        }

        isSending = true
        completedSteps = 0
        totalSteps = items.count * targets.count
        status = .working("Sending…")
        defer {
            isSending = false
            sendingItemID = nil
            startPendingSimulatorPoll()
        }

        if targets.count == 1, let device = targets.first {
            do {
                if !device.isBooted {
                    status = .working("Starting \(device.name)…")
                }
                try await simulatorService.bootIfNeeded(device)
            } catch {
                status = .failure("Could not start \(device.name): \(error.localizedDescription)")
                return
            }
        }

        var succeeded = 0
        var lastFailure: String?

        for item in items.sorted(by: { $0.kind.sendOrder < $1.kind.sendOrder }) {
            guard !Task.isCancelled else {
                status = .idle
                return
            }

            sendingItemID = item.id
            var failures: [String] = []

            for device in targets {
                guard !Task.isCancelled else {
                    status = .idle
                    return
                }

                status = .working("Sending \(completedSteps + 1) of \(totalSteps)…")

                do {
                    try await simulatorService.send(item, to: device)
                } catch {
                    let message = error.localizedDescription
                    failures.append(targets.count > 1 ? "\(device.name): \(message)" : message)
                }

                completedSteps += 1
            }

            if failures.isEmpty {
                removeQueuedItem(item)
                succeeded += 1
            } else if let index = items.firstIndex(where: { $0.id == item.id }) {
                let message = failures.joined(separator: "\n")
                items[index].failure = message
                lastFailure = message
            }
        }

        let noun = succeeded == 1 ? "item" : "items"
        let destination: String
        if targets.count == 1 {
            destination = targets[0].label
        } else {
            let format = isAllPreviewsSelected
                ? String(localized: "simulators.canvas.destinationLabel")
                : String(localized: "simulators.destinationLabel")
            destination = String(format: format, targets.count)
        }

        if let lastFailure {
            let failed = items.filter { $0.failure != nil }.count
            let reason = failed == 1 ? ": \(lastFailure.split(whereSeparator: \.isNewline).first ?? "")" : "."
            status = .failure("Sent \(succeeded) \(noun). \(failed) failed\(reason)", detail: lastFailure)
        } else {
            status = .success("Sent \(succeeded) \(noun) to \(destination).")
        }

        await refreshDevices(preservingStatus: true)
    }

    func showSelectedDevice() async {
        guard let device = selectedDevice, canShowSelectedDevice else {
            return
        }

        isSending = true
        defer {
            isSending = false
            startPendingSimulatorPoll()
        }

        if !device.isBooted {
            status = .working("Starting \(device.name)…")
        }

        do {
            try await simulatorService.show(device)
            status = .idle
        } catch {
            status = .failure("Could not open \(device.name): \(error.localizedDescription)")
        }

        await refreshDevices(preservingStatus: true)
    }

    @discardableResult
    private func startPendingSimulatorPoll() -> Task<Void, Never>? {
        guard isPollRequested, !isBusy, simulatorPollTask == nil else {
            return nil
        }

        let task = Task { [weak self] in
            guard let self else {
                return
            }

            await pollPendingSimulatorInventory()
        }

        simulatorPollTask = task
        return task
    }

    private func pollPendingSimulatorInventory() async {
        defer {
            simulatorPollTask = nil
        }

        while isPollRequested && !isBusy {
            isPollRequested = false
            let revision = inventoryRevision
            let application = simulatorApplication == nil ? try? await simulatorService.simulatorApplication() : nil
            let inventory = await simulatorService.deviceInventory()
            guard !isBusy, inventoryRevision == revision else {
                isPollRequested = true
                continue
            }

            if let application, simulatorApplication == nil {
                simulatorApplication = application
            }

            updateDeviceInventory(inventory)
        }
    }

    private func refreshRunningSimulators() async {
        inventoryRevision += 1
        let inventory = await simulatorService.deviceInventory()
        guard !Task.isCancelled else {
            return
        }

        updateDeviceInventory(inventory)
    }

    @discardableResult
    private func withManagedSimulator(
        _ device: SimulatorDevice,
        failure: String,
        operation: (SimulatorDevice) async throws -> Void
    ) async -> Bool {
        guard canUseSimulator(device) else {
            return false
        }

        workingSimulatorID = device.id
        simulatorShutdownError = nil
        simulatorPanelStatus = .idle
        simulatorPanelStatusDeviceID = device.id
        defer {
            workingSimulatorID = nil
            startPendingSimulatorPoll()
        }

        await refreshRunningSimulators()
        guard !Task.isCancelled,
              let current = devices.first(where: { $0.id == device.id }),
              current.isBooted || (current.deviceSet == .standard && current.isShutdown) else {
            setPanelStatus(.failure(String(localized: "simulators.management.deviceUnavailable"), detail: device.label), for: device)
            return false
        }

        let failureDetail: String?
        do {
            try await operation(current)
            failureDetail = nil
        } catch is CancellationError {
            return false
        } catch {
            failureDetail = error.localizedDescription
        }

        await refreshRunningSimulators()
        if let failureDetail {
            setPanelStatus(.failure(failure, detail: failureDetail), for: device)
            return false
        }

        return !Task.isCancelled
    }

    /// Always set together: another row's action can finish meanwhile.
    private func setPanelStatus(_ status: Status, for device: SimulatorDevice) {
        simulatorPanelStatus = status
        simulatorPanelStatusDeviceID = device.id
    }

    private static func pasteSuccessMessage(for kinds: Set<ItemKind>) -> String {
        if kinds.isSubset(of: [.photo, .video, .livePhoto]) {
            return String(localized: "simulators.management.addedToPhotos")
        }

        guard kinds.count == 1, let kind = kinds.first else {
            return String(localized: "simulators.management.pasteDelivered")
        }

        return switch kind {
        case .photo, .video, .livePhoto:
            String(localized: "simulators.management.addedToPhotos")
        case .link:
            String(localized: "simulators.management.linkOpened")
        case .app:
            String(localized: "simulators.management.appInstalled")
        case .contact:
            String(localized: "simulators.management.addedToContacts")
        case .push:
            String(localized: "simulators.management.notificationSent")
        case .file:
            String(localized: "simulators.management.savedToFiles")
        }
    }

    private func stageClipboardFile(named name: String, contents: @escaping @Sendable () throws -> Data) async throws -> URL {
        let folder = clipboardDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )

            try await Task.detached(priority: .userInitiated) {
                try contents().write(to: file, options: .atomic)
            }.value

            try Task.checkCancellation()
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func updateDeviceInventory(_ inventory: SimulatorDeviceSet.Inventory) {
        let standardDevices: [SimulatorDevice]
        switch inventory.standard {
        case .success(let standard):
            standardDevices = standard
            let sorted = standard.sorted { $0.id < $1.id }
            if lastKnownStandardDevices != sorted {
                lastKnownStandardDevices = sorted
            }

            setInventoryError(nil, for: .standard)
        case .failure(let error):
            standardDevices = []
            setInventoryError(error, for: .standard)
        }

        let previewDevices: [SimulatorDevice]
        switch inventory.previews {
        case .success(let previews):
            previewDevices = previews
            let running = SimulatorList.runningDevices(in: previews)
            if lastKnownCanvasDevices != running {
                lastKnownCanvasDevices = running
            }

            setInventoryError(nil, for: .previews)
        case .failure(let error):
            previewDevices = []
            setInventoryError(error, for: .previews)
        }

        let updatedDevices = (standardDevices + previewDevices).sorted { $0.id < $1.id }
        if devices != updatedDevices {
            devices = updatedDevices
        }

        if !hasLoadedRunningSimulators {
            hasLoadedRunningSimulators = true
        }
    }

    private func repairSelectedDevice() {
        if selectedDevice == nil && !isBroadcastSelected && !isCanvasDestinationSelected {
            let preferredID = SimulatorList.preferredDevice(in: devices)?.id ?? ""
            if selectedDeviceID != preferredID {
                selectedDeviceID = preferredID
            }
        }
    }

    private func setInventoryError(_ error: Error?, for deviceSet: SimulatorDeviceSet) {
        if inventoryErrors[deviceSet]?.failureReason != error?.localizedDescription {
            inventoryErrors[deviceSet] = error.map { .listing(deviceSet, $0) }
        }
    }

    private func removeQueuedItem(_ item: QueueItem) {
        items.removeAll { $0.id == item.id }
        discardClipboardCopy(of: item)
    }

    private func discardClipboardCopy(of item: QueueItem) {
        for url in item.urls {
            let folder = url.deletingLastPathComponent()
            if folder.deletingLastPathComponent() == clipboardDirectory {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }
}
