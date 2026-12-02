import SwiftUI

struct SimParcelSettingsView: View {
    let onDone: () -> Void

    private enum ViewMetrics {
        static let maximumContentWidth: CGFloat = 440
        static let horizontalPadding: CGFloat = 24
        static let verticalPadding: CGFloat = 32
        static let spacing: CGFloat = 24
        static let sectionSpacing: CGFloat = 8
        static let sectionTitleInset: CGFloat = 4
    }

    var body: some View {
        ScrollView {
            VStack(spacing: ViewMetrics.spacing) {
                AppIdentityHeader()

                VStack(alignment: .leading, spacing: ViewMetrics.sectionSpacing) {
                    Text("settings.generalHeader")
                        .font(.headline)
                        .padding(.leading, ViewMetrics.sectionTitleInset)
                        .accessibilityAddTraits(.isHeader)

                    PreferencesCard()
                }
            }
            .frame(maxWidth: ViewMetrics.maximumContentWidth)
            .padding(.horizontal, ViewMetrics.horizontalPadding)
            .padding(.vertical, ViewMetrics.verticalPadding)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PageFooter(title: "settings.doneButton", shortcut: .cancelAction, action: onDone)
        }
    }
}

private struct AppIdentityHeader: View {
    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return String(format: String(localized: "settings.versionLabel"), short, build)
    }()

    private enum ViewMetrics {
        static let iconSize: CGFloat = 72
        static let spacing: CGFloat = 4
        static let iconBottomPadding: CGFloat = 4
    }

    var body: some View {
        VStack(spacing: ViewMetrics.spacing) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: ViewMetrics.iconSize, height: ViewMetrics.iconSize)
                .padding(.bottom, ViewMetrics.iconBottomPadding)
                .accessibilityHidden(true)

            Text("settings.title")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            Text(Self.version)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    SimParcelSettingsView {}
}
