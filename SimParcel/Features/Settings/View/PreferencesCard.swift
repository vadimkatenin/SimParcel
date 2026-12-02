import ServiceManagement
import SwiftUI

/// Appearance and login preferences shared by Settings and onboarding.
struct PreferencesCard: View {
    enum Layout {
        case detailed
        /// Side-by-side switches without descriptions; stacks when they don't fit.
        case compact
    }

    @AppStorage(AppPreferenceKey.showsMenuBarItem) private var showsMenuBarItem = true
    @AppStorage(AppPreferenceKey.hidesDockIcon) private var hidesDockIcon = false
    @State private var loginItem = LoginItemSettings()
    var layout = Layout.detailed

    private enum ViewMetrics {
        static let dividerInset: CGFloat = 50
        static let noticePadding: CGFloat = 12
        static let noticeSpacing: CGFloat = 8
        static let tileSpacing: CGFloat = 10
    }

    var body: some View {
        content
            .animation(.snappy, value: loginItem.needsApproval)
        .animation(.snappy, value: loginItem.errorMessage)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch layout {
        case .detailed:
            VStack(spacing: 0) {
                menuBarRow

                Divider()
                    .padding(.leading, ViewMetrics.dividerInset)

                dockRow

                Divider()
                    .padding(.leading, ViewMetrics.dividerInset)

                loginRow
                loginNotice
            }
            .modifier(PreferenceCardBackground())

        case .compact:
            VStack(spacing: ViewMetrics.tileSpacing) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: ViewMetrics.tileSpacing) {
                        compactAppearanceTiles
                    }

                    VStack(spacing: ViewMetrics.tileSpacing) {
                        compactAppearanceTiles
                    }
                }

                loginRow
                    .modifier(PreferenceCardBackground())

                loginNotice
            }
        }
    }

    @ViewBuilder
    private var compactAppearanceTiles: some View {
        menuBarRow
            .modifier(PreferenceCardBackground())

        dockRow
            .modifier(PreferenceCardBackground())
    }

    private var menuBarRow: some View {
        PreferenceRow(
            title: "settings.showMenuBarToggle",
            description: "settings.showMenuBarDescription",
            showsDescription: layout == .detailed,
            icon: Image("MenuBarIcon"),
            tint: .blue,
            isOn: $showsMenuBarItem
        )
    }

    private var loginRow: some View {
        @Bindable var loginItem = loginItem

        return PreferenceRow(
            title: "settings.launchAtLoginToggle",
            description: "settings.launchAtLoginDescription",
            showsDescription: layout == .detailed,
            icon: Image(systemName: "power"),
            tint: .green,
            isOn: $loginItem.isEnabled
        )
    }

    private var dockRow: some View {
        PreferenceRow(
            title: "settings.hideDockToggle",
            description: showsMenuBarItem ? "settings.hideDockDescription" : "settings.hideDockRequirement",
            showsDescription: layout == .detailed,
            icon: Image(systemName: "dock.rectangle"),
            tint: .purple,
            isOn: Binding(
                get: { showsMenuBarItem && hidesDockIcon },
                set: { hidesDockIcon = $0 }
            )
        )
        .disabled(!showsMenuBarItem)
        .help(showsMenuBarItem ? "settings.hideDockDescription" : "settings.hideDockRequirement")
    }

    @ViewBuilder
    private var loginNotice: some View {
        if loginItem.needsApproval {
            HStack(spacing: ViewMetrics.noticeSpacing) {
                Label("settings.loginApprovalNotice", systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)

                Spacer(minLength: 0)

                Button("settings.loginApprovalButton") {
                    SMAppService.openSystemSettingsLoginItems()
                }
                .controlSize(.small)
            }
            .font(.caption)
            .padding(.horizontal, ViewMetrics.noticePadding)
            .padding(.bottom, layout == .detailed ? ViewMetrics.noticePadding : 0)
            .transition(.opacity)
        }

        if let loginError = loginItem.errorMessage {
            Label {
                Text(String(format: String(localized: "settings.loginItemError"), loginError))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ViewMetrics.noticePadding)
            .padding(.bottom, layout == .detailed ? ViewMetrics.noticePadding : 0)
            .transition(.opacity)
        }
    }
}

private struct PreferenceRow: View {
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let showsDescription: Bool
    let icon: Image
    let tint: Color
    @Binding var isOn: Bool

    private enum ViewMetrics {
        static let spacing: CGFloat = 12
        static let textSpacing: CGFloat = 2
        static let tileSize: CGFloat = 26
        static let glyphSize: CGFloat = 15
        static let tileCornerRadius: CGFloat = 7
        static let padding: CGFloat = 12
    }

    var body: some View {
        HStack(spacing: ViewMetrics.spacing) {
            icon
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .frame(width: ViewMetrics.glyphSize, height: ViewMetrics.glyphSize)
                .frame(width: ViewMetrics.tileSize, height: ViewMetrics.tileSize)
                .background(tint.gradient, in: .rect(cornerRadius: ViewMetrics.tileCornerRadius, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: ViewMetrics.textSpacing) {
                Text(title)
                    .lineLimit(1)

                if showsDescription {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .fixedSize(horizontal: !showsDescription, vertical: false)
            .accessibilityHidden(true)

            Spacer(minLength: 0)

            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityHint(description)
        }
        .padding(ViewMetrics.padding)
    }
}

private struct PreferenceCardBackground: ViewModifier {
    private enum ViewMetrics {
        static let cornerRadius: CGFloat = 12
        static let fillOpacity = 0.045
        static let strokeOpacity = 0.08
    }

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .fill(.primary.opacity(ViewMetrics.fillOpacity))
            }
            .overlay {
                RoundedRectangle(cornerRadius: ViewMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(.primary.opacity(ViewMetrics.strokeOpacity))
            }
    }
}
