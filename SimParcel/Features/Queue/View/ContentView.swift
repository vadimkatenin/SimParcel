import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTargeted = false
    @State private var linkText = ""
    @FocusState private var isQueueFocused: Bool

    private enum ViewMetrics {
        static let minimumWidth: CGFloat = 560
        static let minimumHeight: CGFloat = 460
        static let idealWidth: CGFloat = 640
        static let idealHeight: CGFloat = 580
        static let coveredQueueScale: CGFloat = 0.97
        static let pageInsertionScale: CGFloat = 1.03
    }

    /// Any file can be sent: files that aren't media, contacts, apps or push payloads go to the Files app.
    static let pickableTypes: [UTType] = [.item]

    var body: some View {
        ZStack {
            parcelQueue
                .scaleEffect(model.presentedPage == nil ? 1 : ViewMetrics.coveredQueueScale)
                .disabled(model.presentedPage != nil)
                .accessibilityHidden(model.presentedPage != nil)

            if let page = model.presentedPage {
                pageView(page)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .transition(.opacity.combined(with: .scale(scale: ViewMetrics.pageInsertionScale)))
                    .zIndex(1)
            }
        }
        .animation(.smooth(duration: 0.35), value: model.presentedPage)
        .toolbar {
            ToolbarItem {
                Button { [weak model] in
                    model?.toggleSettings()
                } label: {
                    Label("settings.title", systemImage: "gearshape")
                        .symbolVariant(model.presentedPage == .settings ? .fill : .none)
                }
                .help("settings.title")
                .disabled(model.isIntroductionPresented)
                .accessibilityAddTraits(model.presentedPage == .settings ? .isSelected : [])
            }
        }
        .frame(
            minWidth: ViewMetrics.minimumWidth,
            idealWidth: ViewMetrics.idealWidth,
            minHeight: ViewMetrics.minimumHeight,
            idealHeight: ViewMetrics.idealHeight
        )
    }

    @ViewBuilder
    private func pageView(_ page: AppModel.MainPage) -> some View {
        switch page {
        case .settings:
            SimParcelSettingsView { [weak model] in
                model?.closePage()
            }
        case .welcome, .whatsNew:
            WhatsNewView(isFirstLaunch: page == .welcome, showsPreferences: model.asksForPreferences) { [weak model] in
                model?.closePage()
            }
        }
    }

    private var parcelQueue: some View {
        @Bindable var model = model

        return VStack(spacing: 0) {
            SimulatorBar()
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

            Divider()

            queue
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            FooterBar()
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isSending else {
                return false
            }

            Task {
                await model.add(urls)
            }
            return true
        } isTargeted: { isTargeted in
            withAnimation(.easeOut(duration: 0.15)) {
                isDropTargeted = isTargeted && !model.isSending
            }
        }
        .fileImporter(
            isPresented: $model.isFilePickerPresented,
            allowedContentTypes: Self.pickableTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task {
                    await model.add(urls)
                }
            case .failure(let error):
                model.reportFilePickerError(error)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isQueueFocused)
        .onPasteCommand(of: QueueClipboard.pasteableTypes) { _ in
            Task {
                await QueueClipboard.paste(into: model)
            }
        }
        .onAppear {
            isQueueFocused = true
        }
        .alert("Add Link", isPresented: $model.isLinkPromptPresented) {
            TextField("myapp://path", text: $linkText)
            Button("Add") {
                let text = linkText
                linkText = ""
                Task {
                    await model.addLink(text)
                }
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {
                linkText = ""
            }
        } message: {
            Text("The link opens in the simulator, so you can test web pages, universal links and deep links.")
        }
        .task {
            await model.refreshDevices(preservingStatus: true)
        }
    }

    @ViewBuilder
    private var queue: some View {
        ZStack {
            if model.items.isEmpty {
                EmptyDropZone(isTargeted: isDropTargeted)
                    .padding(20)
                    .transition(.opacity)
            } else {
                QueueGrid()
                    .transition(.opacity)
                    .overlay {
                        if isDropTargeted {
                            DropHighlight()
                                .padding(8)
                                .transition(.opacity)
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.items.isEmpty)
    }
}

// MARK: - Simulator

private struct SimulatorBar: View {
    private struct ManagementPresentation: Identifiable {
        let id = UUID()
    }

    @Environment(AppModel.self) private var model
    @State private var managementPresentation: ManagementPresentation?

    private enum PickerCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[VerticalAlignment.center]
        }
    }

    private static let pickerCenter = VerticalAlignment(PickerCenter.self)

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            controls
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    private var controls: some View {
        @Bindable var model = model

        return HStack(alignment: Self.pickerCenter, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if model.devices.isEmpty {
                    Text(model.isRefreshing ? "Looking for simulators…" : "No simulators")
                        .font(.headline)
                    Text("Simulators with an installed iOS runtime appear here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Simulator", selection: $model.selectedDeviceID) {
                        Text("All Running Simulators")
                            .tag(AppModel.allRunningID)

                        if !model.bootedCanvasDevices.isEmpty || model.isAllPreviewsSelected {
                            Text("simulators.canvas.allLabel")
                                .tag(AppModel.allPreviewsID)
                        }

                        if model.isCanvasDestinationSelected && !model.isAllPreviewsSelected && model.selectedDevice == nil {
                            Text("simulators.canvas.unavailableLabel")
                                .tag(model.selectedDeviceID)
                        }

                        Divider()

                        if !model.runningDevices.isEmpty {
                            Section("Running") {
                                ForEach(model.runningDevices) { device in
                                    Text(device.label)
                                        .tag(device.id)
                                }
                            }
                        }

                        if !model.bootedCanvasDevices.isEmpty {
                            Section("simulators.canvas.bootedSection") {
                                ForEach(model.bootedCanvasDevices) { device in
                                    Text(device.label)
                                        .tag(device.id)
                                }
                            }
                        }

                        ForEach(model.shutdownRuntimeGroups) { group in
                            Section(group.runtime.name) {
                                ForEach(group.devices) { device in
                                    Text(device.name)
                                        .tag(device.id)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(model.isBusy)
                    .alignmentGuide(Self.pickerCenter) { $0[VerticalAlignment.center] }

                    TargetStateLabel()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task {
                    await model.showSelectedDevice()
                }
            } label: {
                Label(model.showSimulatorTitle, systemImage: "arrow.up.forward.app")
                    .labelStyle(.titleAndIcon)
            }
            .help(model.showSimulatorHelp)
            .disabled(!model.canShowSelectedDevice)

            Button {
                managementPresentation = managementPresentation == nil ? ManagementPresentation() : nil
            } label: {
                Label {
                    Text("simulators.management.title")
                } icon: {
                    Image("MenuBarIcon")
                }
            }
            .help("simulators.management.title")
            .popover(item: $managementPresentation, arrowEdge: .bottom) { presentation in
                RunningSimulatorsView(onDismiss: {
                    if managementPresentation?.id == presentation.id {
                        managementPresentation = nil
                    }
                })
                .environment(model)
            }

            Button {
                Task {
                    await model.refreshDevices()
                }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .help("Reload the list of simulators")
            .keyboardShortcut("r")
            .disabled(model.isBusy)
        }
    }

    private var symbolName: String {
        if model.isBroadcastSelected {
            return "rectangle.stack"
        }

        return model.selectedDevice?.symbolName ?? "iphone"
    }
}

private struct TargetStateLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isRunning ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            Text(model.targetStateText)
                .lineLimit(2)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(model.targetStateText)
    }

    private var isRunning: Bool {
        !model.targets.isEmpty && model.targets.allSatisfy(\.isBooted)
    }
}

// MARK: - Drop zone

private struct EmptyDropZone: View {
    @Environment(AppModel.self) private var model
    @State private var clipboard: ClipboardPreview?
    let isTargeted: Bool

    private enum ViewMetrics {
        static let spacing: CGFloat = 18
        static let textSpacing: CGFloat = 4
        static let buttonSpacing: CGFloat = 10
        static let padding: CGFloat = 24
        static let iconTileSize: CGFloat = 76
        static let iconTileCornerRadius: CGFloat = 20
        static let iconFillOpacity = 0.12
        static let zoneCornerRadius: CGFloat = 18
        static let targetedFillOpacity = 0.1
        static let idleFillOpacity = 0.35
        static let targetedLineWidth: CGFloat = 2
        static let idleLineWidth: CGFloat = 1.5
        static let dash: [CGFloat] = [8, 6]
    }

    var body: some View {
        VStack(spacing: ViewMetrics.spacing) {
            iconTile

            VStack(spacing: ViewMetrics.textSpacing) {
                Text(isTargeted ? "queue.dropTargetedTitle" : "queue.dropTitle")
                    .font(.title3.weight(.semibold))
                    .contentTransition(.opacity)

                Text("queue.dropSubtitle")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: ViewMetrics.buttonSpacing) {
                Button { [weak model] in
                    model?.isFilePickerPresented = true
                } label: {
                    Label("queue.chooseFilesButton", systemImage: "folder")
                }

                Button { [weak model] in
                    model?.isLinkPromptPresented = true
                } label: {
                    Label("queue.addLinkButton", systemImage: "link")
                }

                if let clipboard {
                    PasteQueueButton(preview: clipboard)
                        .buttonStyle(.borderedProminent)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .controlSize(.large)
            .disabled(model.isSending)

            if clipboard == nil {
                Text("queue.pasteShortcutHint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .padding(ViewMetrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: ViewMetrics.zoneCornerRadius, style: .continuous)
                .fill(
                    isTargeted
                        ? AnyShapeStyle(.tint.opacity(ViewMetrics.targetedFillOpacity))
                        : AnyShapeStyle(.quaternary.opacity(ViewMetrics.idleFillOpacity))
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: ViewMetrics.zoneCornerRadius, style: .continuous)
                .strokeBorder(
                    isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                    style: StrokeStyle(
                        lineWidth: isTargeted ? ViewMetrics.targetedLineWidth : ViewMetrics.idleLineWidth,
                        dash: isTargeted ? [] : ViewMetrics.dash
                    )
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("queue.dropZoneAccessibilityLabel")
        .animation(.snappy, value: clipboard)
        .task {
            clipboard = await QueueClipboard.preview()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                clipboard = await QueueClipboard.preview()
            }
        }
    }

    private var iconTile: some View {
        Image(systemName: isTargeted ? "arrow.down.circle.fill" : "photo.stack")
            .font(.largeTitle)
            .imageScale(.large)
            .foregroundStyle(.tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: ViewMetrics.iconTileSize, height: ViewMetrics.iconTileSize)
            .background(
                .tint.opacity(ViewMetrics.iconFillOpacity),
                in: .rect(cornerRadius: ViewMetrics.iconTileCornerRadius, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

private struct DropHighlight: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(.tint.opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.tint, lineWidth: 2)
            }
            .overlay {
                Label("queue.dropTargetedTitle", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
            }
            .allowsHitTesting(false)
    }
}

// MARK: - Footer

private struct FooterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            StatusView()
                .frame(maxWidth: .infinity, alignment: .leading)

            if !model.items.isEmpty {
                Menu("Add More") {
                    Button("queue.chooseFilesButton") {
                        model.isFilePickerPresented = true
                    }

                    Button("queue.addLinkButton") {
                        model.isLinkPromptPresented = true
                    }

                    PasteQueueButton()
                }
                .fixedSize()
                .disabled(model.isSending)
            }

            Button {
                Task {
                    await model.sendAll()
                }
            } label: {
                Text(model.sendTitle)
                    .frame(minWidth: 120)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.canSend)
        }
        .controlSize(.large)
    }
}

private struct PasteQueueButton: View {
    @Environment(AppModel.self) private var model
    /// `nil` shows a plain Paste item, for menus that can't follow the clipboard.
    var preview: ClipboardPreview?

    var body: some View {
        Button { [weak model] in
            Task {
                guard let model else {
                    return
                }

                await QueueClipboard.paste(into: model)
            }
        } label: {
            if let preview {
                Label(preview.pasteButtonTitle, systemImage: preview.symbolName)
            } else {
                Text("queue.pasteButton")
            }
        }
        .help("queue.pasteShortcutTooltip")
    }
}

private struct StatusView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isSending && model.totalSteps > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    statusText
                    ProgressView(value: Double(model.completedSteps), total: Double(model.totalSteps))
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 220)
                }
            } else {
                statusText
            }
        }
        .lineLimit(2)
        .animation(.default, value: model.status)
    }

    @ViewBuilder
    private var statusText: some View {
        switch model.status {
        case .idle:
            Text(model.idleStatusMessage)
                .foregroundStyle(.secondary)
        case .info(let message, let detail):
            Label(message, systemImage: "info.circle")
                .foregroundStyle(.secondary)
                .help(detail ?? message)
        case .working(let message):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(message)
            }
            .foregroundStyle(.secondary)
        case .success(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failure(let message, let detail):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(detail ?? message)
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel())
}
