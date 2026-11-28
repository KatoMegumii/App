import SwiftUI

struct FloatingRefreshButton: View {
    let isRefreshing: Bool
    let accessibilityIdentifier: String
    let accessibilityHint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(TiebaPureTheme.ColorToken.primaryAccent)
                }
            }
            .frame(width: 46, height: 46)
            .background(.ultraThinMaterial, in: Circle())
            .overlay {
                Circle()
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            }
            .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(isRefreshing)
        .accessibilityLabel("刷新")
        .accessibilityHint(accessibilityHint)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}
