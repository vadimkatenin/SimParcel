import Foundation
import Observation
import Testing

@MainActor
struct AppModelTests {
    @Test func panelPasteTargetsOneDeviceWithoutChangingQueueOrSelection() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [standard, preview])
        let selection = SelectionStore(standard.id)
        let model = AppModel(simulatorService: service, selectionStore: selection)
        await model.refreshDevices()
        await model.addLink("https://example.com/already-in-queue")
        let originalQueue = model.items

        let clipboardLink = try #require(URL(string: "https://example.com/pasted"))
        await model.pasteClipboard(.urls([clipboardLink]), to: preview)

        #expect(await service.deliveryIDs == [preview.id])
        #expect(await service.deliveredURLs == [clipboardLink])
        #expect(model.items == originalQueue)
        #expect(selection.selectedSimulatorID == standard.id)
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.linkOpened")))
        #expect(model.simulatorPanelStatusDeviceID == preview.id)
    }

    @Test func panelPasteReportsEmptyClipboardAndSkipsStoppedSimulators() async throws {
        let running = try SimulatorFixtures.device(in: .previews)
        let stopped = try SimulatorFixtures.device(in: .standard, isBooted: false)
        let service = ServiceStub(devices: [running, stopped])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(stopped.id))
        await model.refreshDevices()

        await model.pasteClipboard(nil, to: running)
        #expect(model.simulatorPanelStatus == .info(String(localized: "simulators.management.nothingToPaste")))
        #expect(model.simulatorPanelStatusDeviceID == running.id)

        let link = try #require(URL(string: "https://example.com"))
        await model.pasteClipboard(.urls([link]), to: stopped)
        #expect(await service.deliveryIDs.isEmpty)
    }

    @Test func followingChangesRefreshesOncePerChange() async throws {
        let service = ServiceStub(devices: [try SimulatorFixtures.device(in: .standard)])
        let model = AppModel(
            simulatorService: service,
            selectionStore: SelectionStore(""),
            changeObserver: ChangeStub(changeCount: 2)
        )

        await model.followSimulatorChanges()

        #expect(await service.inventoryReads == 3)
        #expect(model.managedRunningDevices.count == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func pendingPollSurvivesCancellationOfItsFirstCaller() async throws {
        let stopped = try SimulatorFixtures.device(in: .standard, isBooted: false)
        let running = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [stopped])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(""))
        await releasingInventoryOnCancellation(service) {
            await service.holdNextInventory()
            let firstPoll = Task {
                await model.pollSimulators()
            }

            await waitUntilHeld(service)
            await service.replaceDevices([running])
            await model.pollSimulators()
            firstPoll.cancel()
            await service.releaseInventory()
            await firstPoll.value
        }

        #expect(model.managedRunningDevices.map(\.id) == [running.id])
    }

    @Test(.timeLimit(.minutes(1)))
    func externalChangeDuringExplicitRefreshUpdatesRunningDevices() async throws {
        let stopped = try SimulatorFixtures.device(in: .standard, isBooted: false)
        let running = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [stopped])
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        let model = AppModel(
            simulatorService: service,
            selectionStore: SelectionStore(stopped.id),
            launchHistory: LaunchHistory(),
            changeObserver: ChangeStub(stream: changes)
        )
        let follower = Task {
            await model.followSimulatorChanges()
        }

        defer {
            continuation.finish()
            follower.cancel()
        }

        await waitForInventory(model) { $0.hasLoadedRunningSimulators }
        await releasingInventoryOnCancellation(service) {
            await service.holdNextInventory()
            let refresh = Task {
                await model.refreshDevices()
            }

            await waitUntilHeld(service)
            await service.replaceDevices([running])
            continuation.yield()
            continuation.finish()
            await follower.value
            await service.releaseInventory()
            await refresh.value
        }

        await waitForInventory(model) { !$0.managedRunningDevices.isEmpty }
        #expect(model.managedRunningDevices.map(\.id) == [running.id])
    }

    @Test(.timeLimit(.minutes(1)))
    func panelOpenReportsItsOwnOutcomeWhenAnotherRowCopiesAnIdentifier() async throws {
        let target = try SimulatorFixtures.device(in: .standard)
        let other = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [target, other])
        let model = AppModel(
            simulatorService: service,
            selectionStore: SelectionStore(target.id),
            launchHistory: LaunchHistory(),
            clipboardWriter: ClipboardStub()
        )
        await model.refreshDevices()
        await service.failOpening(true)
        await releasingInventoryOnCancellation(service) {
            await service.holdNextInventory()
            let open = Task {
                await model.openManagedSimulator(target)
            }

            await waitUntilHeld(service)
            await service.holdNextInventory()
            await service.releaseInventory()
            await waitUntilHeld(service)
            model.copyIdentifier(of: other)
            await service.releaseInventory()

            #expect(await open.value == false)
            #expect(model.simulatorPanelStatusDeviceID == target.id)
            #expect(model.simulatorPanelStatus == .failure(
                String(localized: "simulators.management.openDeviceError"),
                detail: "Could not open Device Hub."
            ))
        }

        await service.failOpening(false)
        #expect(await model.openManagedSimulator(target))
        #expect(await service.shownIDs == [target.id])
    }

    @Test func rowResultStaysOnItsDeviceWhenAnotherRowActsMeanwhile() async throws {
        let target = try SimulatorFixtures.device(in: .standard)
        let other = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [target, other])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(target.id), clipboardWriter: ClipboardStub())
        await model.refreshDevices()
        await service.holdNextInventory()
        let link = try #require(URL(string: "https://example.com"))
        let paste = Task {
            await model.pasteClipboard(.urls([link]), to: target)
        }

        await waitUntilHeld(service)
        model.copyIdentifier(of: other)
        await service.releaseInventory()
        await paste.value

        #expect(model.simulatorPanelStatusDeviceID == target.id)
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.linkOpened")))
    }

    @Test func rowActionsCopyToClipboardAndToggleAppearance() async throws {
        let device = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [device])
        let clipboard = ClipboardStub()
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id), clipboardWriter: clipboard)
        await model.refreshDevices()

        await model.copyScreenshot(of: device)
        #expect(clipboard.image == ServiceStub.screenshot)
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.screenshotCopied")))
        #expect(model.simulatorPanelStatusDeviceID == device.id)

        await model.toggleAppearance(of: device)
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.darkAppearanceOn")))

        model.copyIdentifier(of: device)
        #expect(clipboard.text == device.udid)
        #expect(model.clipboardWriteCount == 2)
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.udidCopied")))
    }

    @Test func eraseRestartsRunningDeviceAndSkipsCanvasDevices() async throws {
        let device = try SimulatorFixtures.device(in: .standard)
        let canvas = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [device, canvas])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id))
        await model.refreshDevices()

        model.requestErase(of: canvas)
        #expect(model.deviceToErase == nil)
        await model.eraseSimulator(canvas)
        #expect(await service.erasedIDs.isEmpty)

        model.requestErase(of: device)
        #expect(model.deviceToErase == device)
        await model.eraseSimulator(device)

        #expect(model.deviceToErase == nil)
        #expect(await service.shutdownIDs == [device.id])
        #expect(await service.erasedIDs == [device.id])
        #expect(await service.shownIDs == [device.id])
        #expect(model.simulatorPanelStatus == .success(String(localized: "simulators.management.erased")))
    }

    @Test(arguments: ["lastUsedAt", "lastBootedAt"])
    func recentPanelDevicesUseLastUsedTimeAndExcludeRunningDevices(timestampKey: String) async throws {
        let fixture = try SimulatorFixtures.response(for: .standard)
        let inventory = try #require(JSONSerialization.jsonObject(with: fixture) as? [String: Any])
        let runtimeGroups = try #require(inventory["devices"] as? [String: [[String: Any]]])
        let runtime = try #require(runtimeGroups.keys.sorted().first)
        let devices = try #require(runtimeGroups[runtime])
        let first = try #require(devices.first)
        let firstID = try #require(first["udid"] as? String)
        let running = try SimulatorFixtures.device(in: .previews)

        let response = [
            "devices": [
                runtime: [
                    first.merging(["state": "Shutdown", timestampKey: "2026-10-19T04:03:00.123Z"]) { _, value in value }
                ]
            ]
        ]
        let parsed = try SimulatorList.parse(JSONSerialization.data(withJSONObject: response))
        let service = ServiceStub(devices: parsed + [running])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(""))
        await model.pollSimulators()

        #expect(model.selectedDeviceID.isEmpty)
        #expect(model.managedRunningDevices.map(\.id) == [running.id])
        #expect(model.recentlyOpenedSimulators.map(\.id) == [firstID])
        #expect(!model.isBusy)

        await service.failListing(true)
        await model.pollSimulators()
        let recent = try #require(model.recentlyOpenedSimulators.first)
        #expect(recent.id == firstID)
        #expect(!model.canUseSimulator(recent))
    }

    @Test func quitsNewlyBootedDevicesAndRetainsPartialFailures() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [standard])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(AppModel.allRunningID))
        await model.refreshDevices()
        await service.replaceDevices([standard, preview])
        await service.failShutdown(of: preview)

        await model.shutdownSimulators()

        #expect(Set(await service.shutdownIDs) == [standard.id, preview.id])
        #expect(model.managedRunningDevices.map(\.id) == [preview.id])
        #expect(model.simulatorShutdownError?.failureReason?.contains(preview.udid.suffix(6)) == true)
        #expect(model.stoppingSimulatorIDs.isEmpty)
        #expect(!model.isWorking(on: preview))
        #expect(model.canQuitAllSimulators)
    }

    @Test func preservesStandardShutdownWhenCanvasInventoryFails() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [standard, preview])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(AppModel.allPreviewsID))
        await model.refreshDevices()
        await service.failPreviewListing()
        await model.refreshDevices()

        #expect(!model.runningSimulatorListErrors.isEmpty)
        #expect(!model.canQuitAllSimulators)
        #expect(model.canShutDownSimulator(standard))
        #expect(!model.canShutDownSimulator(preview))
        #expect(model.targets.isEmpty)

        await model.shutdownSimulators(standard)
        #expect(await service.shutdownIDs == [standard.id])
        #expect(model.managedRunningDevices.map(\.id) == [preview.id])
    }

    @Test func preservesCanvasShutdownWhenStandardInventoryFails() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [standard, preview])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(standard.id))
        await model.refreshDevices()
        await service.failListing(true)
        await model.refreshDevices()

        #expect(!model.runningSimulatorListErrors.isEmpty)
        #expect(!model.canQuitAllSimulators)
        #expect(!model.canShutDownSimulator(standard))
        #expect(model.canShutDownSimulator(preview))
        #expect(model.selectedDeviceID == standard.id)

        await model.shutdownSimulators(preview)
        #expect(await service.shutdownIDs == [preview.id])
        #expect(model.managedRunningDevices.map(\.id) == [standard.id])
    }

    @Test func welcomesNewUsersWithPreferencesAndSkipsCurrentWhatsNew() {
        let history = LaunchHistory()
        let model = makeModel(history)
        #expect(model.presentedPage == .welcome)
        #expect(model.asksForPreferences)

        model.showSettings()
        #expect(model.presentedPage == .welcome)

        model.closePage()
        #expect(model.presentedPage == nil)
        #expect(!model.asksForPreferences)
        #expect(history.hasCompletedSetup)
        #expect(makeModel(history).presentedPage == nil)
    }

    @Test func welcomeReturnsWhenQuitBeforeFinishing() {
        let history = LaunchHistory()
        #expect(makeModel(history).presentedPage == .welcome)

        let relaunch = LaunchHistory(seenWhatsNewID: history.seenWhatsNewID, hasUsedEarlierVersion: true)
        let model = makeModel(relaunch)
        #expect(model.presentedPage == .welcome)
        #expect(model.asksForPreferences)
    }

    @Test func showsWhatsNewWithPreferencesToUpgradingUsersOnce() {
        let history = LaunchHistory(hasUsedEarlierVersion: true)
        let model = makeModel(history)
        #expect(model.presentedPage == .whatsNew)
        #expect(model.asksForPreferences)

        model.closePage()
        #expect(history.seenWhatsNewID == AppModel.whatsNewID)
        #expect(history.hasCompletedSetup)
        #expect(makeModel(history).presentedPage == nil)
    }

    @Test func laterReleasesShowWhatsNewWithoutAskingForPreferencesAgain() {
        let history = LaunchHistory(seenWhatsNewID: "earlier-release", hasCompletedSetup: true)
        let model = makeModel(history)
        #expect(model.presentedPage == .whatsNew)
        #expect(!model.asksForPreferences)

        model.closePage()
        model.toggleSettings()
        #expect(model.presentedPage == .settings)

        model.toggleSettings()
        #expect(model.presentedPage == nil)
        #expect(history.seenWhatsNewID == AppModel.whatsNewID)
    }

    @Test func clearingPanelFeedbackKeepsInventoryErrors() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [standard])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(standard.id))
        await model.refreshDevices()
        await model.pasteClipboard(nil, to: standard)
        #expect(model.simulatorPanelStatus != .idle)

        await service.failPreviewListing()
        await model.pollSimulators()
        model.clearSimulatorPanelFeedback()

        #expect(model.simulatorPanelStatus == .idle)
        #expect(model.simulatorShutdownError == nil)
        #expect(model.runningSimulatorListErrors.count == 1)
    }

    @Test func preservesShowFailureAndClearsItAfterSuccessfulRetry() async throws {
        let device = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [device])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id))
        await model.refreshDevices()
        await service.failOpening(true)
        await model.showSelectedDevice()

        guard case .failure = model.status else {
            Issue.record("Automatic refresh erased the Show failure.")
            return
        }

        await service.failOpening(false)
        await model.showSelectedDevice()
        #expect(model.status == .idle)
        #expect(!model.isBusy)
    }

    @Test func reportsAnAutomaticRefreshFailure() async throws {
        let device = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [device])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id))
        await model.refreshDevices()
        await service.failListing(true)
        await model.showSelectedDevice()

        guard case .failure(let message, _) = model.status else {
            Issue.record("The failed refresh must remain visible.")
            return
        }

        #expect(message.hasPrefix("Could not list simulators:"))
        #expect(!model.isBusy)
    }

    @Test func keepsStandardAndCanvasBroadcastsSeparate() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let service = ServiceStub(devices: [standard, preview])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(AppModel.allRunningID))
        await model.refreshDevices()
        #expect(model.targets.map(\.id) == [standard.id])
        #expect(model.runningDevices.map(\.id) == [standard.id])
        #expect(model.bootedCanvasDevices.map(\.id) == [preview.id])

        model.selectedDeviceID = AppModel.allPreviewsID
        #expect(model.targets.map(\.id) == [preview.id])
        #expect(!model.canShowSelectedDevice)
        await model.addLink("https://example.com")
        await model.sendAll()

        #expect(await service.deliveryIDs == [preview.id])
        #expect(model.items.isEmpty)
        guard case .success = model.status else {
            Issue.record("The Canvas broadcast should succeed.")
            return
        }
    }

    @Test func keepsEmptyCanvasBroadcastSelected() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let model = AppModel(
            simulatorService: ServiceStub(devices: [standard]),
            selectionStore: SelectionStore(AppModel.allPreviewsID)
        )
        await model.refreshDevices()

        #expect(model.selectedDeviceID == AppModel.allPreviewsID)
        #expect(model.targets.isEmpty)
        #expect(!model.canSend)
        #expect(!model.canShowSelectedDevice)
    }

    @Test func doesNotRetargetAnUnavailableCanvasSelection() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let model = AppModel(
            simulatorService: ServiceStub(devices: [standard]),
            selectionStore: SelectionStore(preview.id)
        )
        await model.refreshDevices()
        await model.addLink("https://example.com")

        #expect(model.selectedDeviceID == preview.id)
        #expect(model.isCanvasDestinationSelected)
        #expect(model.targets.isEmpty)
        #expect(!model.canSend)
    }

    @Test func persistsStandardAndNamespacedCanvasSelections() async throws {
        let standard = try SimulatorFixtures.device(in: .standard)
        let preview = try SimulatorFixtures.device(in: .previews)
        let store = SelectionStore(standard.id)
        let model = AppModel(simulatorService: ServiceStub(devices: [standard, preview]), selectionStore: store)
        await model.refreshDevices()
        #expect(model.selectedDevice?.id == standard.id)

        model.selectedDeviceID = preview.id
        #expect(store.selectedSimulatorID == preview.id)
        #expect(preview.id == "previews:\(preview.udid)")
        #expect(!model.canShowSelectedDevice)
    }

    @Test func preservesSendFailuresAndAllowsRetry() async throws {
        let device = try SimulatorFixtures.device(in: .standard)
        let service = ServiceStub(devices: [device])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id))
        await model.refreshDevices()
        await model.addLink("https://example.com")
        await service.failSending(true)
        await model.sendAll()

        #expect(model.items.count == 1)
        #expect(model.failedCount == 1)
        #expect(model.canSend)
        guard case .failure = model.status else {
            Issue.record("The failed send must remain visible.")
            return
        }

        await service.failSending(false)
        await model.sendAll()
        #expect(model.items.isEmpty)
        guard case .success = model.status else {
            Issue.record("A successful retry must clear the prior failure.")
            return
        }
    }

    @Test func matchesShowButtonToDeviceStateAndApplication() async throws {
        let device = try SimulatorFixtures.device(in: .standard, isBooted: false)
        let service = ServiceStub(devices: [device])
        let model = AppModel(simulatorService: service, selectionStore: SelectionStore(device.id))
        await model.refreshDevices()
        #expect(model.showSimulatorTitle == String(localized: "simulators.runButton"))

        let running = try SimulatorFixtures.device(in: .standard)
        await service.replaceDevices([running])
        await model.refreshDevices()
        #expect(model.showSimulatorTitle == String(localized: "simulators.deviceHubButton"))
    }

    private final class SelectionStore: SimulatorSelectionStoring {
        var selectedSimulatorID: String

        init(_ selectedSimulatorID: String) {
            self.selectedSimulatorID = selectedSimulatorID
        }
    }

    private func waitUntilHeld(_ service: ServiceStub) async {
        while !Task.isCancelled, await !service.isHoldingInventory {
            await Task.yield()
        }
    }

    private func releasingInventoryOnCancellation(_ service: ServiceStub, operation: () async -> Void) async {
        await withTaskCancellationHandler(operation: operation) {
            Task {
                await service.cancelHeldInventory()
            }
        }
    }

    private func waitForInventory(_ model: AppModel, until isReady: (AppModel) -> Bool) async {
        while !Task.isCancelled {
            let (updates, continuation) = AsyncStream.makeStream(of: Void.self)
            let ready = withObservationTracking {
                isReady(model)
            } onChange: {
                continuation.yield()
                continuation.finish()
            }

            if ready {
                continuation.finish()
                return
            }

            var iterator = updates.makeAsyncIterator()
            _ = await iterator.next()
        }
    }

    private func makeModel(_ history: LaunchHistory) -> AppModel {
        AppModel(simulatorService: ServiceStub(devices: []), selectionStore: SelectionStore(""), launchHistory: history)
    }

    private final class LaunchHistory: LaunchHistoryStoring {
        var seenWhatsNewID: String
        var hasCompletedSetup: Bool
        let hasUsedEarlierVersion: Bool

        init(seenWhatsNewID: String = "", hasCompletedSetup: Bool = false, hasUsedEarlierVersion: Bool = false) {
            self.seenWhatsNewID = seenWhatsNewID
            self.hasCompletedSetup = hasCompletedSetup
            self.hasUsedEarlierVersion = hasUsedEarlierVersion
        }
    }

    private struct ChangeStub: SimulatorChangeObserving {
        let stream: AsyncStream<Void>

        init(stream: AsyncStream<Void>) {
            self.stream = stream
        }

        init(changeCount: Int) {
            let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
            for _ in 0..<changeCount {
                continuation.yield()
            }

            continuation.finish()
            stream = changes
        }

        func changes() -> AsyncStream<Void> {
            stream
        }
    }

    private final class ClipboardStub: ClipboardWriting {
        private(set) var text: String?
        private(set) var image: Data?

        func copy(_ text: String) {
            self.text = text
        }

        func copyImage(png: Data) {
            image = png
        }
    }

    private actor ServiceStub: SimulatorServicing {
        static let screenshot = Data([0x89, 0x50, 0x4E, 0x47])
        private var devices: [SimulatorDevice]
        private var appearance = SimulatorAppearance.light
        private var listingFails = false
        private var previewListingFails = false
        private var openingFails = false
        private var sendingFails = false
        private var failedShutdownID: SimulatorDevice.ID?
        private(set) var deliveryIDs: [String] = []
        private(set) var deliveredURLs: [URL] = []
        private(set) var shutdownIDs: [String] = []
        private(set) var shownIDs: [String] = []
        private(set) var erasedIDs: [String] = []
        private(set) var inventoryReads = 0
        private var holdsNextInventory = false
        private var inventoryHoldCancelled = false
        private var heldInventory: CheckedContinuation<Void, Never>?

        var isHoldingInventory: Bool {
            heldInventory != nil
        }

        init(devices: [SimulatorDevice]) {
            self.devices = devices
        }

        func deviceInventory() async -> SimulatorDeviceSet.Inventory {
            inventoryReads += 1
            let standard: Result<[SimulatorDevice], Error> = listingFails
                ? .failure(SimulatorServiceError.invalidResponse)
                : .success(devices.filter { $0.deviceSet == .standard })
            let previews: Result<[SimulatorDevice], Error> = previewListingFails
                ? .failure(SimulatorServiceError.invalidResponse)
                : .success(devices.filter { $0.deviceSet == .previews && $0.isBooted })
            if holdsNextInventory {
                holdsNextInventory = false
                await withCheckedContinuation { continuation in
                    heldInventory = continuation
                }
            }

            return SimulatorDeviceSet.Inventory(
                standard: standard,
                previews: previews
            )
        }

        /// The next read keeps the devices it saw until `releaseInventory()`.
        func holdNextInventory() {
            holdsNextInventory = !inventoryHoldCancelled
        }

        func releaseInventory() {
            heldInventory?.resume()
            heldInventory = nil
        }

        func cancelHeldInventory() {
            inventoryHoldCancelled = true
            holdsNextInventory = false
            releaseInventory()
        }

        func simulatorApplication() async throws -> SimulatorApplication {
            .deviceHub(URL(fileURLWithPath: "/Applications/Xcode_27.app/Contents/Applications/DeviceHub.app"))
        }

        func bootIfNeeded(_ device: SimulatorDevice) async throws {}

        func show(_ device: SimulatorDevice) async throws {
            if openingFails {
                throw SimulatorServiceError.commandFailed("Could not open Device Hub.")
            }

            shownIDs.append(device.id)
        }

        func shutdown(_ device: SimulatorDevice) async throws {
            shutdownIDs.append(device.id)
            if device.id == failedShutdownID {
                throw SimulatorServiceError.commandFailed("Device is busy.")
            }

            devices.removeAll { $0.id == device.id }
        }

        func send(_ item: QueueItem, to device: SimulatorDevice) async throws {
            if sendingFails {
                throw SimulatorServiceError.commandFailed("The link could not be opened.")
            }

            deliveryIDs.append(device.id)
            deliveredURLs.append(contentsOf: item.urls)
        }

        func screenshot(of device: SimulatorDevice) async throws -> Data {
            Self.screenshot
        }

        func toggleAppearance(of device: SimulatorDevice) async throws -> SimulatorAppearance {
            appearance = appearance.toggled
            return appearance
        }

        func erase(_ device: SimulatorDevice) async throws {
            erasedIDs.append(device.id)
        }

        func failListing(_ fails: Bool) {
            listingFails = fails
        }

        func failPreviewListing() {
            previewListingFails = true
        }

        func failOpening(_ fails: Bool) {
            openingFails = fails
        }

        func failSending(_ fails: Bool) {
            sendingFails = fails
        }

        func failShutdown(of device: SimulatorDevice) {
            failedShutdownID = device.id
        }

        func replaceDevices(_ devices: [SimulatorDevice]) {
            self.devices = devices
        }
    }
}
