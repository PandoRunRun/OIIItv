import SwiftUI

enum AppTheme {
    static let canvas = Color(red: 0.039, green: 0.039, blue: 0.047) // #0A0A0C
    static let cardFallback = Color.white.opacity(0.06)
    static let subtleBorder = Color.white.opacity(0.10)
    static let textSecondary = Color.white.opacity(0.62)
}

extension View {
    /// Applies native Liquid Glass on tvOS 26+, gracefully falls back to ultraThinMaterial on tvOS 17/18.
    @ViewBuilder
    func liquidGlassSurface(cornerRadius: CGFloat = 18) -> some View {
        #if compiler(>=6.2)
        if #available(tvOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(AppTheme.subtleBorder, lineWidth: 1)
                )
        }
        #else
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.subtleBorder, lineWidth: 1)
            )
        #endif
    }
}

/// Removes tvOS 26's default white frosted platter behind focusable media cards,
/// leaving focus elevation/border strictly under our own card content's control.
struct CleanMediaButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
