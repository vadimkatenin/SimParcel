import SwiftUI

/// Introduces SimParcel on first launch, or the current release to someone who used it before.
struct WhatsNewView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRevealed = false
    let isFirstLaunch: Bool
    let showsPreferences: Bool
    let onContinue: () -> Void

    private enum ViewMetrics {
        static let maximumContentWidth: CGFloat = 500
        static let horizontalPadding: CGFloat = 28
        static let topPadding: CGFloat = 22
        static let bottomPadding: CGFloat = 20
        static let spacing: CGFloat = 20
        static let featureSpacing: CGFloat = 14
        static let sectionSpacing: CGFloat = 8
        static let sectionTitleInset: CGFloat = 4
        static let glowOpacity = 0.22
        static let glowRadius: CGFloat = 300
        static let revealOffset: CGFloat = 14
        static let revealStagger = 0.07
    }

    var body: some View {
        ScrollView {
            VStack(spacing: ViewMetrics.spacing) {
                WhatsNewHeader(isFirstLaunch: isFirstLaunch)
                    .modifier(reveal(at: 0))

                VStack(alignment: .leading, spacing: ViewMetrics.featureSpacing) {
                    ForEach(Array(features.enumerated()), id: \.element) { index, feature in
                        FeatureRow(feature: feature)
                            .modifier(reveal(at: index + 1))
                    }
                }

                if showsPreferences {
                    VStack(alignment: .leading, spacing: ViewMetrics.sectionSpacing) {
                        Text("whatsNew.preferencesHeader")
                            .font(.headline)
                            .padding(.leading, ViewMetrics.sectionTitleInset)
                            .accessibilityAddTraits(.isHeader)

                        PreferencesCard(layout: .compact)
                    }
                    .modifier(reveal(at: features.count + 1))
                }
            }
            .frame(maxWidth: ViewMetrics.maximumContentWidth)
            .padding(.horizontal, ViewMetrics.horizontalPadding)
            .padding(.top, ViewMetrics.topPadding)
            .padding(.bottom, ViewMetrics.bottomPadding)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                RadialGradient(
                    colors: [Color.accentColor.opacity(ViewMetrics.glowOpacity), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: ViewMetrics.glowRadius
                )
                .accessibilityHidden(true)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PageFooter(
                title: isFirstLaunch ? "whatsNew.getStartedButton" : "whatsNew.continueButton",
                shortcut: .defaultAction,
                action: onContinue
            )
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.82)) {
                isRevealed = true
            }
        }
    }

    private var features: [WhatsNewFeature] {
        isFirstLaunch ? [.dropFiles, .menuBar, .paste] : [.menuBar, .quitAll, .paste]
    }

    private func reveal(at index: Int) -> RevealModifier {
        RevealModifier(
            isRevealed: isRevealed || reduceMotion,
            offset: ViewMetrics.revealOffset,
            delay: Double(index) * ViewMetrics.revealStagger
        )
    }
}

private enum WhatsNewFeature {
    case dropFiles
    case menuBar
    case quitAll
    case paste

    var icon: Image {
        switch self {
        case .dropFiles:
            Image(systemName: "tray.and.arrow.down")
        case .menuBar:
            Image("MenuBarIcon")
        case .quitAll:
            Image(systemName: "stop.circle")
        case .paste:
            Image(systemName: "doc.on.clipboard")
        }
    }

    var tint: Color {
        switch self {
        case .dropFiles:
            .indigo
        case .menuBar:
            .blue
        case .quitAll:
            .red
        case .paste:
            .purple
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .dropFiles:
            "whatsNew.dropFilesTitle"
        case .menuBar:
            "whatsNew.menuBarTitle"
        case .quitAll:
            "whatsNew.quitAllTitle"
        case .paste:
            "whatsNew.pasteTitle"
        }
    }

    var description: LocalizedStringKey {
        switch self {
        case .dropFiles:
            "whatsNew.dropFilesDescription"
        case .menuBar:
            "whatsNew.menuBarDescription"
        case .quitAll:
            "whatsNew.quitAllDescription"
        case .paste:
            "whatsNew.pasteDescription"
        }
    }
}

private struct WhatsNewHeader: View {
    let isFirstLaunch: Bool

    private enum ViewMetrics {
        static let iconSize: CGFloat = 64
        static let spacing: CGFloat = 4
        static let iconBottomPadding: CGFloat = 4
        static let shadowOpacity = 0.18
        static let shadowRadius: CGFloat = 10
        static let shadowOffset: CGFloat = 4
    }

    var body: some View {
        VStack(spacing: ViewMetrics.spacing) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: ViewMetrics.iconSize, height: ViewMetrics.iconSize)
                .shadow(color: .black.opacity(ViewMetrics.shadowOpacity), radius: ViewMetrics.shadowRadius, y: ViewMetrics.shadowOffset)
                .padding(.bottom, ViewMetrics.iconBottomPadding)
                .accessibilityHidden(true)

            Text(isFirstLaunch ? "whatsNew.welcomeTitle" : "whatsNew.title")
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text(isFirstLaunch ? "whatsNew.welcomeSubtitle" : "whatsNew.subtitle")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FeatureRow: View {
    let feature: WhatsNewFeature

    private enum ViewMetrics {
        static let spacing: CGFloat = 14
        static let textSpacing: CGFloat = 2
        static let tileSize: CGFloat = 36
        static let glyphSize: CGFloat = 20
        static let tileCornerRadius: CGFloat = 10
    }

    var body: some View {
        HStack(alignment: .top, spacing: ViewMetrics.spacing) {
            feature.icon
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .frame(width: ViewMetrics.glyphSize, height: ViewMetrics.glyphSize)
                .frame(width: ViewMetrics.tileSize, height: ViewMetrics.tileSize)
                .background(feature.tint.gradient, in: .rect(cornerRadius: ViewMetrics.tileCornerRadius, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: ViewMetrics.textSpacing) {
                Text(feature.title)
                    .font(.headline)

                Text(feature.description)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RevealModifier: ViewModifier {
    let isRevealed: Bool
    let offset: CGFloat
    let delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(isRevealed ? 1 : 0)
            .offset(y: isRevealed ? 0 : offset)
            .animation(.spring(response: 0.55, dampingFraction: 0.82).delay(delay), value: isRevealed)
    }
}

#Preview("Welcome") {
    WhatsNewView(isFirstLaunch: true, showsPreferences: true) {}
}

#Preview("What's New") {
    WhatsNewView(isFirstLaunch: false, showsPreferences: false) {}
}
