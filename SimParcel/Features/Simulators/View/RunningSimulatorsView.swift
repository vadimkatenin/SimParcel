import SwiftUI

struct RunningSimulatorsView: View {
    @Environment(AppModel.self) private var model
    @State private var clipboard: ClipboardPreview?
    let onOpenWindow: (() -> Void)?
    let onOpenSettings: (() -> Void)?
    let onDismiss: (() -> Void)?

    private enum ViewMetrics {
        static let panelWidth: CGFloat = 352
        static let contentInset: CGFloat = 12
        static let headerTopPadding: CGFloat = 14
        static let headerBottomPadding: CGFloat = 12
        static let sectionSpacing: CGFloat = 12
        static let rowSpacing: CGFloat = 2
        static let listVerticalPadding: CGFloat = 10
        static let feedbackSpacing: CGFloat = 6
        static let visibleRowLimit = 6
        static let scrollHeight: CGFloat = 318
    }

    init(
        onOpenWindow: (() -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.onOpenWindow = onOpenWindow
        self.onOpenSettings = onOpenSettings
        self.onDismiss = onDismiss
        _clipboard = State(initialValue: QueueClipboard.typePreview())
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(
                runningCount: model.managedRunningDevices.count,
                canQuitAll: model.canQuitAllSimulators,
                isQuittingAll: model.stoppingSimulatorIDs.count > 1,
                onQuitAll: quitAll
            )
            .padding(.horizontal, ViewMetrics.contentInset)
            .padding(.top, ViewMetrics.headerTopPadding)
            .padding(.bottom, ViewMetrics.headerBottomPadding)

            if let clipboard {
                ClipboardCard(preview: clipboard)
                    .padding(.horizontal, ViewMetrics.contentInset)
                    .transition(.opacity)
            }

            deviceList

            feedback

            if let onOpenWindow, let onOpenSettings {
                Divider()

                PanelFooter(onOpenSettings: onOpenSettings, onOpenWindow: onOpenWindow)
            }
        }
        .frame(width: ViewMetrics.panelWidth)
        .fixedSize(horizontal: true, vertical: true)
        .animation(.snappy(duration: 0.3), value: animationState)
        .task { [weak model] in
            await model?.monitorRunningSimulators()
        }
        .task(id: model.clipboardWriteCount) {
            clipboard = await QueueClipboard.preview()
        }
        .onDisappear { [weak model] in
            model?.clearSimulatorPanelFeedback()
        }
        .confirmationDialog(
            eraseTitle,
            isPresented: isEraseConfirmationPresented,
            presenting: model.deviceToErase
        ) { device in
            Button("simulators.management.eraseConfirmButton", role: .destructive) {
                run { model in
                    await model.eraseSimulator(device)
                }
            }

            Button("cancel", role: .cancel) {
                model.cancelErase()
            }
        } message: { _ in
            Text("simulators.management.eraseMessage")
        }
    }

    @ViewBuilder
    private var deviceList: some View {
        let rowCount = model.managedRunningDevices.count + model.recentlyOpenedSimulators.count
        if rowCount > ViewMetrics.visibleRowLimit {
            ScrollView {
                deviceSections
            }
            .frame(height: ViewMetrics.scrollHeight)
        } else {
            deviceSections
        }
    }

    private var deviceSections: some View {
        let running = model.managedRunningDevices
        let recent = model.recentlyOpenedSimulators

        return VStack(alignment: .leading, spacing: ViewMetrics.sectionSpacing) {
            if !model.hasLoadedRunningSimulators {
                PlaceholderRows()
                    .transition(.opacity)
            } else if running.isEmpty && recent.isEmpty {
                if model.runningSimulatorListErrors.isEmpty {
                    EmptyPanelState()
                        .transition(.opacity)
                }
            } else {
                deviceList(running: running, recent: recent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ViewMetrics.contentInset - ViewMetrics.rowSpacing)
        .padding(.vertical, ViewMetrics.listVerticalPadding)
    }

    @ViewBuilder
    private var feedback: some View {
        let items = feedbackItems
        if !items.isEmpty {
            VStack(spacing: ViewMetrics.feedbackSpacing) {
                ForEach(items) { item in
                    FeedbackBanner(item: item)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, ViewMetrics.contentInset)
            .padding(.bottom, ViewMetrics.contentInset)
        }
    }

    private var feedbackItems: [PanelFeedback] {
        var items = model.runningSimulatorListErrors.map {
            PanelFeedback(message: $0.localizedDescription, detail: $0.failureReason)
        }

        if let error = model.simulatorShutdownError {
            items.append(PanelFeedback(message: error.localizedDescription, detail: error.failureReason))
        }

        return items
    }

    private var eraseTitle: String {
        String(format: String(localized: "simulators.management.eraseTitle"), model.deviceToErase?.name ?? "")
    }

    private var isEraseConfirmationPresented: Binding<Bool> {
        Binding {
            model.deviceToErase != nil
        } set: { [weak model] isPresented in
            if !isPresented {
                model?.cancelErase()
            }
        }
    }

    private var animationState: [String] {
        let rows = (model.managedRunningDevices + model.recentlyOpenedSimulators).map {
            "\($0.id):\($0.isBooted):\(model.isWorking(on: $0))"
        }

        return rows + feedbackItems.map(\.id) + [
            "\(model.hasLoadedRunningSimulators)",
            clipboard?.title ?? "",
            "\(model.simulatorPanelStatusDeviceID ?? ""):\(model.simulatorPanelStatus)"
        ]
    }

    /// One list, so a device slides between sections instead of being re-added.
    /// The Running header stays while empty to keep the panel height.
    private func deviceList(running: [SimulatorDevice], recent: [SimulatorDevice]) -> some View {
        let shown = running + recent
        var entries = [PanelListEntry.header(.running)] + running.map(PanelListEntry.device)
        if !recent.isEmpty {
            entries += [PanelListEntry.header(.recent)] + recent.map(PanelListEntry.device)
        }

        return VStack(alignment: .leading, spacing: ViewMetrics.rowSpacing) {
            ForEach(entries) { entry in
                switch entry {
                case .header(let section):
                    SectionHeader(section: section, isEmpty: section == .running && running.isEmpty)
                        .padding(.top, section == .recent ? ViewMetrics.sectionSpacing - ViewMetrics.rowSpacing : 0)
                case .device(let device):
                    DeviceRow(
                        device: device,
                        subtitle: subtitle(for: device, among: shown),
                        status: model.simulatorPanelStatusDeviceID == device.id ? model.simulatorPanelStatus : .idle,
                        showsPaste: clipboard != nil && device.isBooted,
                        canUse: model.canUseSimulator(device),
                        canToggle: device.isBooted ? model.canShutDownSimulator(device) : model.canUseSimulator(device),
                        isWorking: model.isWorking(on: device),
                        showTitle: showTitle,
                        onAction: { action in
                            perform(action, on: device)
                        }
                    )
                    .transition(.opacity)
                }
            }
        }
    }

    private var showTitle: String {
        model.simulatorApplication?.showTitle ?? String(localized: "simulators.management.bringToFrontButton")
    }

    private func subtitle(for device: SimulatorDevice, among shown: [SimulatorDevice]) -> String {
        var parts = [device.runtime.name]
        if device.deviceSet == .previews {
            parts.append(String(localized: "simulators.management.canvasLabel"))
        }

        let hasTwin = shown.contains { $0.id != device.id && $0.name == device.name && $0.runtime == device.runtime }
        if hasTwin {
            parts.append(String(device.udid.suffix(6)))
        }

        return parts.joined(separator: " · ")
    }

    private func quitAll() {
        Task { [weak model] in
            await model?.shutdownSimulators()
        }
    }

    private func perform(_ action: DeviceRowAction, on device: SimulatorDevice) {
        switch action {
        case .open:
            run { [onDismiss] model in
                await model.openManagedSimulator(device)
                if device.isBooted, !model.hasPanelFailure(on: device) {
                    onDismiss?()
                }
            }
        case .paste:
            let contents = QueueClipboard.snapshot()
            run { model in
                await model.pasteClipboard(contents, to: device)
            }
        case .toggle:
            run { model in
                if device.isBooted {
                    await model.shutdownSimulators(device)
                } else {
                    await model.openManagedSimulator(device)
                }
            }
        case .copyScreenshot:
            run { model in
                await model.copyScreenshot(of: device)
            }
        case .toggleAppearance:
            run { model in
                await model.toggleAppearance(of: device)
            }
        case .copyIdentifier:
            model.copyIdentifier(of: device)
        case .erase:
            model.requestErase(of: device)
        }
    }

    private func run(_ operation: @escaping @MainActor (AppModel) async -> Void) {
        Task { [weak model] in
            if let model {
                await operation(model)
            }
        }
    }
}

private enum DeviceRowAction {
    /// Starts a stopped device or brings a running one to the front.
    case open
    case paste
    case toggle
    case copyScreenshot
    case toggleAppearance
    case copyIdentifier
    case erase
}

private enum PanelSection {
    case running
    case recent
}

private enum PanelListEntry: Identifiable {
    case header(PanelSection)
    case device(SimulatorDevice)

    var id: String {
        switch self {
        case .header(.running):
            "header.running"
        case .header(.recent):
            "header.recent"
        case .device(let device):
            device.id
        }
    }
}

private struct SectionHeader: View {
    let section: PanelSection
    let isEmpty: Bool

    private enum ViewMetrics {
        static let labelInset: CGFloat = 8
    }

    var body: some View {
        HStack {
            Text(section == .running ? "simulators.management.runningHeader" : "simulators.management.recentHeader")
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            if isEmpty {
                Text("simulators.management.noneRunningLabel")
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, ViewMetrics.labelInset)
    }
}

private struct PanelFeedback: Identifiable {
    let message: String
    let detail: String?

    var id: String {
        message + (detail ?? "")
    }
}

private struct PanelHeader: View {
    let runningCount: Int
    let canQuitAll: Bool
    let isQuittingAll: Bool
    let onQuitAll: () -> Void

    private enum ViewMetrics {
        static let spacing: CGFloat = 10
        static let titleSpacing: CGFloat = 1
    }

    var body: some View {
        HStack(spacing: ViewMetrics.spacing) {
            BrandTile()

            VStack(alignment: .leading, spacing: ViewMetrics.titleSpacing) {
                Text("simulators.management.title")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(runningCount)))
            }

            Spacer(minLength: 0)

            if runningCount > 0 {
                quitAllButton
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
    }

    private var quitAllButton: some View {
        Button(action: onQuitAll) {
            Label {
                Text("simulators.management.quitAllButton")
            } icon: {
                if isQuittingAll {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "stop.fill")
                }
            }
        }
        .buttonStyle(PanelCapsuleButtonStyle(tint: .red))
        .disabled(!canQuitAll)
        .help("simulators.management.quitAllHint")
    }

    private var summary: String {
        runningCount == 0
            ? String(localized: "simulators.management.idleSummary")
            : String(format: String(localized: "simulators.management.runningSummary"), runningCount)
    }
}

private struct BrandTile: View {
    private enum ViewMetrics {
        static let size: CGFloat = 32
        static let glyphSize: CGFloat = 20
        static let cornerRadius: CGFloat = 8
        static let highlightOpacity = 0.35
    }

    var body: some View {
        Image("MenuBarIcon")
            .resizable()
            .frame(width: ViewMetrics.glyphSize, height: ViewMetrics.glyphSize)
            .foregroundStyle(.white)
            .frame(width: ViewMetrics.size, height: ViewMetrics.size)
            .background {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .fill(Color.accentColor.gradient)
            }
            .overlay {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(ViewMetrics.highlightOpacity), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

private struct ClipboardCard: View {
    let preview: ClipboardPreview

    private enum ViewMetrics {
        static let spacing: CGFloat = 10
        static let iconSize: CGFloat = 30
        static let iconCornerRadius: CGFloat = 8
        static let padding: CGFloat = 9
        static let cornerRadius: CGFloat = 12
        static let fillOpacity = 0.045
        static let strokeOpacity = 0.07
        static let iconFillOpacity = 0.14
        static let titleSpacing: CGFloat = 1
    }

    var body: some View {
        HStack(spacing: ViewMetrics.spacing) {
            Image(systemName: preview.symbolName)
                .font(.body.weight(.medium))
                .foregroundStyle(.tint)
                .frame(width: ViewMetrics.iconSize, height: ViewMetrics.iconSize)
                .background {
                    RoundedRectangle(cornerRadius: ViewMetrics.iconCornerRadius, style: .continuous)
                        .fill(.tint.opacity(ViewMetrics.iconFillOpacity))
                }

            VStack(alignment: .leading, spacing: ViewMetrics.titleSpacing) {
                Text(preview.title)
                    .font(.callout.weight(.medium))

                Text(preview.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(ViewMetrics.padding)
        .background {
            RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                .fill(.primary.opacity(ViewMetrics.fillOpacity))
        }
        .overlay {
            RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(ViewMetrics.strokeOpacity))
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DeviceRow: View {
    @State private var isHovered = false
    let device: SimulatorDevice
    let subtitle: String
    let status: AppModel.Status
    let showsPaste: Bool
    let canUse: Bool
    let canToggle: Bool
    let isWorking: Bool
    let showTitle: String
    let onAction: (DeviceRowAction) -> Void

    private enum ViewMetrics {
        static let spacing: CGFloat = 10
        static let actionSpacing: CGFloat = 4
        static let titleSpacing: CGFloat = 1
        static let horizontalPadding: CGFloat = 6
        static let verticalPadding: CGFloat = 5
        static let cornerRadius: CGFloat = 10
        static let hoverOpacity = 0.07
    }

    var body: some View {
        HStack(spacing: ViewMetrics.spacing) {
            summary

            HStack(spacing: ViewMetrics.actionSpacing) {
                if showsPaste {
                    pasteButton
                        .transition(.opacity)
                }

                toggleButton

                DeviceActionsMenu(
                    device: device,
                    canUse: canUse,
                    showTitle: showTitle,
                    isEmphasized: isHovered,
                    onAction: onAction
                )
            }
        }
        .padding(.horizontal, ViewMetrics.horizontalPadding)
        .padding(.vertical, ViewMetrics.verticalPadding)
        .background {
            RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                .fill(.primary.opacity(isHovered ? ViewMetrics.hoverOpacity : 0))
        }
        .contentShape(.rect(cornerRadius: ViewMetrics.cornerRadius))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }

    private var summary: some View {
        HStack(spacing: ViewMetrics.spacing) {
            DeviceTile(symbolName: device.symbolName, isRunning: device.isBooted, isWorking: isWorking)

            VStack(alignment: .leading, spacing: ViewMetrics.titleSpacing) {
                Text(device.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)

                RowSubtitle(subtitle: subtitle, status: status)
            }
            .layoutPriority(1)

            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .onTapGesture {
            if isOpenable {
                onAction(.open)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpenable ? .isButton : [])
        .accessibilityAction {
            if isOpenable {
                onAction(.open)
            }
        }
        .help(device.label)
    }

    private var isOpenable: Bool {
        device.deviceSet == .standard && canUse
    }

    private var pasteButton: some View {
        Button {
            onAction(.paste)
        } label: {
            Image(systemName: "doc.on.clipboard")
        }
        .buttonStyle(PanelIconButtonStyle(tint: .accentColor, isEmphasized: isHovered))
        .disabled(!canUse)
        .help("simulators.management.pasteHint")
        .accessibilityLabel(formattedLabel("simulators.management.pasteAccessibilityLabel"))
    }

    private var toggleButton: some View {
        Button {
            onAction(.toggle)
        } label: {
            Image(systemName: device.isBooted ? "stop.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
                .opacity(isWorking ? 0 : 1)
                .overlay {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                            .transition(.opacity)
                    }
                }
        }
        .buttonStyle(PanelIconButtonStyle(tint: device.isBooted ? .red : .accentColor, isEmphasized: isHovered))
        .disabled(!canToggle)
        .help(device.isBooted ? "simulators.management.shutdownButton" : "simulators.management.startButton")
        .accessibilityLabel(formattedLabel(
            device.isBooted ? "simulators.management.shutdownAccessibilityLabel" : "simulators.management.startAccessibilityLabel"
        ))
    }

    private func formattedLabel(_ key: String.LocalizationValue) -> String {
        String(format: String(localized: key), device.name, subtitle)
    }
}

private struct DeviceActionsMenu: View {
    let device: SimulatorDevice
    let canUse: Bool
    let showTitle: String
    let isEmphasized: Bool
    let onAction: (DeviceRowAction) -> Void

    var body: some View {
        Menu {
            if device.isBooted {
                runningActions

                Divider()
            }

            Button("simulators.management.copyIdentifierButton", systemImage: "number") {
                onAction(.copyIdentifier)
            }

            if device.deviceSet == .standard {
                Divider()

                Button("simulators.management.eraseButton", systemImage: "trash", role: .destructive) {
                    onAction(.erase)
                }
                .disabled(!canUse)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PanelIconButtonStyle(tint: .primary, isEmphasized: isEmphasized))
        .fixedSize()
        .help("simulators.management.moreActionsHint")
        .accessibilityLabel(String(format: String(localized: "simulators.management.moreActionsAccessibilityLabel"), device.name))
    }

    @ViewBuilder
    private var runningActions: some View {
        if device.deviceSet == .standard {
            Button(showTitle, systemImage: "macwindow") {
                onAction(.open)
            }
            .disabled(!canUse)
        }

        Button("simulators.management.copyScreenshotButton", systemImage: "camera") {
            onAction(.copyScreenshot)
        }
        .disabled(!canUse)

        if device.deviceSet == .standard {
            Button("simulators.management.toggleAppearanceButton", systemImage: "circle.lefthalf.filled") {
                onAction(.toggleAppearance)
            }
            .disabled(!canUse)
        }
    }
}

/// Replaces the runtime line with the last action's result, so the panel keeps its height.
private struct RowSubtitle: View {
    let subtitle: String
    let status: AppModel.Status

    private enum ViewMetrics {
        static let iconSpacing: CGFloat = 3
    }

    var body: some View {
        Group {
            switch status {
            case .success(let message):
                feedback(message, detail: nil, symbolName: "checkmark.circle.fill", tint: .green)
            case .failure(let message, let detail):
                feedback(message, detail: detail, symbolName: "exclamationmark.triangle.fill", tint: .orange)
            case .info(let message, let detail):
                feedback(message, detail: detail, symbolName: "info.circle.fill", tint: .secondary)
            case .idle, .working:
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .transition(.opacity)
    }

    private func feedback(_ message: String, detail: String?, symbolName: String, tint: Color) -> some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: symbolName)
        }
        .labelStyle(CompactLabelStyle(spacing: ViewMetrics.iconSpacing))
        .foregroundStyle(tint)
        .help(detail ?? message)
    }
}

private struct DeviceTile: View {
    let symbolName: String
    let isRunning: Bool
    let isWorking: Bool

    private enum ViewMetrics {
        static let size: CGFloat = 32
        static let cornerRadius: CGFloat = 8
        static let dotSize: CGFloat = 9
        static let dotRingWidth: CGFloat = 1.5
        static let dotOffset: CGFloat = 2
    }

    var body: some View {
        Image(systemName: symbolName)
            .font(.body)
            .foregroundStyle(isRunning ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .symbolEffect(.pulse, isActive: isWorking)
            .frame(width: ViewMetrics.size, height: ViewMetrics.size)
            .background {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .fill(isRunning ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.quaternary))
            }
            .overlay(alignment: .bottomTrailing) {
                if isRunning {
                    Circle()
                        .fill(.green)
                        .overlay {
                            Circle()
                                .strokeBorder(.white, lineWidth: ViewMetrics.dotRingWidth)
                        }
                        .frame(width: ViewMetrics.dotSize, height: ViewMetrics.dotSize)
                        .offset(x: ViewMetrics.dotOffset, y: ViewMetrics.dotOffset)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .accessibilityHidden(true)
    }
}

private struct PlaceholderRows: View {
    private enum ViewMetrics {
        static let rowCount = 2
        static let spacing: CGFloat = 10
        static let rowSpacing: CGFloat = 10
        static let tileSize: CGFloat = 32
        static let tileCornerRadius: CGFloat = 8
        static let lineHeight: CGFloat = 9
        static let titleWidth: CGFloat = 132
        static let subtitleWidth: CGFloat = 72
        static let lineSpacing: CGFloat = 6
        static let padding: CGFloat = 6
        static let dimmedOpacity = 0.45
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ViewMetrics.rowSpacing) {
            ForEach(0..<ViewMetrics.rowCount, id: \.self) { _ in
                row
            }
        }
        .padding(ViewMetrics.padding)
        .phaseAnimator([1, ViewMetrics.dimmedOpacity]) { content, opacity in
            content
                .opacity(opacity)
        } animation: { _ in
            .easeInOut(duration: 0.8)
        }
        .accessibilityElement()
        .accessibilityLabel("simulators.management.loadingStatus")
    }

    private var row: some View {
        HStack(spacing: ViewMetrics.spacing) {
            RoundedRectangle(cornerRadius: ViewMetrics.tileCornerRadius, style: .continuous)
                .fill(.quaternary)
                .frame(width: ViewMetrics.tileSize, height: ViewMetrics.tileSize)

            VStack(alignment: .leading, spacing: ViewMetrics.lineSpacing) {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: ViewMetrics.titleWidth, height: ViewMetrics.lineHeight)

                Capsule()
                    .fill(.quaternary)
                    .frame(width: ViewMetrics.subtitleWidth, height: ViewMetrics.lineHeight)
            }
        }
    }
}

private struct EmptyPanelState: View {
    private enum ViewMetrics {
        static let spacing: CGFloat = 6
        static let glyphSize: CGFloat = 34
        static let verticalPadding: CGFloat = 14
        static let horizontalPadding: CGFloat = 24
    }

    var body: some View {
        VStack(spacing: ViewMetrics.spacing) {
            Image("MenuBarIcon")
                .resizable()
                .frame(width: ViewMetrics.glyphSize, height: ViewMetrics.glyphSize)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            Text("simulators.management.emptyTitle")
                .font(.callout.weight(.medium))

            Text("simulators.management.emptyHint")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ViewMetrics.horizontalPadding)
        .padding(.vertical, ViewMetrics.verticalPadding)
    }
}

private struct FeedbackBanner: View {
    let item: PanelFeedback

    private enum ViewMetrics {
        static let spacing: CGFloat = 8
        static let textSpacing: CGFloat = 2
        static let padding: CGFloat = 10
        static let cornerRadius: CGFloat = 10
        static let fillOpacity = 0.12
        static let detailLineLimit = 4
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ViewMetrics.spacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: ViewMetrics.textSpacing) {
                Text(item.message)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = item.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(ViewMetrics.detailLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .help(detail)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(ViewMetrics.padding)
        .background {
            RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                .fill(.orange.opacity(ViewMetrics.fillOpacity))
        }
        .accessibilityElement(children: .combine)
    }

}

private struct PanelFooter: View {
    let onOpenSettings: () -> Void
    let onOpenWindow: () -> Void

    private enum ViewMetrics {
        static let spacing: CGFloat = 2
        static let horizontalPadding: CGFloat = 6
        static let verticalPadding: CGFloat = 6
    }

    var body: some View {
        HStack(spacing: ViewMetrics.spacing) {
            Button(action: onOpenSettings) {
                Label("simulators.management.settingsButton", systemImage: "gearshape")
            }

            Button(action: onOpenWindow) {
                Label("simulators.management.openAppButton", systemImage: "macwindow")
            }

            Spacer(minLength: 0)

            Button {
                NSApp.terminate(nil)
            } label: {
                Label("simulators.management.quitAppButton", systemImage: "power")
            }
            .help("simulators.management.quitAppHint")
        }
        .buttonStyle(PanelFooterButtonStyle())
        .padding(.horizontal, ViewMetrics.horizontalPadding)
        .padding(.vertical, ViewMetrics.verticalPadding)
    }
}

private struct PanelIconButtonStyle: ButtonStyle {
    let tint: Color
    let isEmphasized: Bool

    func makeBody(configuration: Configuration) -> some View {
        PanelIconButton(configuration: configuration, tint: tint, isEmphasized: isEmphasized)
    }
}

private struct PanelIconButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let configuration: ButtonStyleConfiguration
    let tint: Color
    let isEmphasized: Bool

    private enum ViewMetrics {
        static let size: CGFloat = 28
        static let restingOpacity = 0.1
        static let hoverOpacity = 0.2
        static let pressedScale: CGFloat = 0.92
    }

    var body: some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(foreground)
            .frame(width: ViewMetrics.size, height: ViewMetrics.size)
            .background {
                Circle()
                    .fill(tint.opacity(backgroundOpacity))
            }
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? ViewMetrics.pressedScale : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .animation(.easeOut(duration: 0.15), value: isEmphasized)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private var foreground: AnyShapeStyle {
        guard isEnabled else {
            return AnyShapeStyle(.tertiary)
        }

        return isEmphasized || isHovered ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary)
    }

    private var backgroundOpacity: Double {
        guard isEnabled else {
            return 0
        }

        if isHovered {
            return ViewMetrics.hoverOpacity
        }

        return isEmphasized ? ViewMetrics.restingOpacity : 0
    }
}

private struct PanelCapsuleButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        PanelCapsuleButton(configuration: configuration, tint: tint)
    }
}

private struct PanelCapsuleButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    let configuration: ButtonStyleConfiguration
    let tint: Color

    private enum ViewMetrics {
        static let horizontalPadding: CGFloat = 10
        static let verticalPadding: CGFloat = 5
        static let restingOpacity = 0.12
        static let hoverOpacity = 0.22
        static let pressedScale: CGFloat = 0.94
        static let iconSpacing: CGFloat = 5
    }

    var body: some View {
        configuration.label
            .labelStyle(CompactLabelStyle(spacing: ViewMetrics.iconSpacing))
            .font(.caption.weight(.semibold))
            .foregroundStyle(isEnabled ? AnyShapeStyle(tint) : AnyShapeStyle(.tertiary))
            .padding(.horizontal, ViewMetrics.horizontalPadding)
            .padding(.vertical, ViewMetrics.verticalPadding)
            .background {
                Capsule()
                    .fill(isEnabled ? AnyShapeStyle(tint.opacity(isHovered ? ViewMetrics.hoverOpacity : ViewMetrics.restingOpacity)) : AnyShapeStyle(.quaternary))
            }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? ViewMetrics.pressedScale : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

private struct PanelFooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelFooterButton(configuration: configuration)
    }
}

private struct PanelFooterButton: View {
    @State private var isHovered = false
    let configuration: ButtonStyleConfiguration

    private enum ViewMetrics {
        static let horizontalPadding: CGFloat = 8
        static let verticalPadding: CGFloat = 5
        static let cornerRadius: CGFloat = 7
        static let hoverOpacity = 0.08
        static let pressedOpacity = 0.14
        static let iconSpacing: CGFloat = 5
    }

    var body: some View {
        configuration.label
            .labelStyle(CompactLabelStyle(spacing: ViewMetrics.iconSpacing))
            .font(.callout)
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.horizontal, ViewMetrics.horizontalPadding)
            .padding(.vertical, ViewMetrics.verticalPadding)
            .background {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .fill(.primary.opacity(backgroundOpacity))
            }
            .contentShape(.rect(cornerRadius: ViewMetrics.cornerRadius))
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { hovering in
                isHovered = hovering
            }
    }

    private var backgroundOpacity: Double {
        if configuration.isPressed {
            return ViewMetrics.pressedOpacity
        }

        return isHovered ? ViewMetrics.hoverOpacity : 0
    }
}

private struct CompactLabelStyle: LabelStyle {
    let spacing: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon

            configuration.title
        }
    }
}
