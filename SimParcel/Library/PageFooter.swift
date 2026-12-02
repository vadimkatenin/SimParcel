import SwiftUI

/// Bottom bar of a page shown over the queue.
struct PageFooter: View {
    let title: LocalizedStringKey
    let shortcut: KeyboardShortcut
    let action: () -> Void

    private enum ViewMetrics {
        static let buttonWidth: CGFloat = 200
        static let verticalPadding: CGFloat = 14
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            Button(action: action) {
                Text(title)
                    .frame(maxWidth: ViewMetrics.buttonWidth)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(shortcut)
            .padding(.vertical, ViewMetrics.verticalPadding)
        }
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
