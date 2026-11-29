import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var isDropTargeted = false
    @State private var linkText = ""

    /// Any file can be sent: files that aren't media, contacts, apps or push payloads go to the Files app.
    static let pickableTypes: [UTType] = [.item]

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 0) {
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
        .frame(minWidth: 560, minHeight: 460)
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
            await model.refreshDevices()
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
    @Environment(AppModel.self) private var model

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
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: isTargeted ? "arrow.down.circle.fill" : "photo.stack")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(isTargeted ? "Release to add" : "Drop photos, videos and more")
                    .font(.title3.weight(.semibold))

                Text("Apps, push payloads, contacts, links, and any file for the Files app")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Button("Choose Files…") {
                    model.isFilePickerPresented = true
                }

                Button("Add Link…") {
                    model.isLinkPromptPresented = true
                }
            }
            .controlSize(.large)
            .disabled(model.isSending)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(isTargeted ? AnyShapeStyle(.tint.opacity(0.1)) : AnyShapeStyle(.quaternary.opacity(0.35)))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                    style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: isTargeted ? [] : [8, 6])
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drop zone for photos, videos and other files")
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
                Label("Release to add", systemImage: "plus.circle.fill")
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
                    Button("Choose Files…") {
                        model.isFilePickerPresented = true
                    }

                    Button("Add Link…") {
                        model.isLinkPromptPresented = true
                    }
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
