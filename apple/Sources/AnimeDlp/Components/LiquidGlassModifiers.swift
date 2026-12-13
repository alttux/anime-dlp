import SwiftUI

struct PaletteCardModifier: ViewModifier {
    @EnvironmentObject var themeManager: ThemeManager
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        let colors = themeManager.colors
        #if os(macOS)
        let systemCardFill = Color(nsColor: .controlBackgroundColor).opacity(0.75)
        #else
        let systemCardFill = Color(uiColor: .secondarySystemGroupedBackground).opacity(0.85)
        #endif
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colors.isSystem ? systemCardFill : colors.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func themedCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(PaletteCardModifier(cornerRadius: cornerRadius))
    }
}

/// Primary suggested action button supporting Liquid Glass + LGBTQ rainbow gradient parity with GTK.
struct SuggestedPillButtonStyle: ButtonStyle {
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let colors = themeManager.colors
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .foregroundStyle(colors.isRainbowButton ? Color.white : colors.accentForeground)
            .background {
                if colors.isRainbowButton {
                    Capsule()
                        .fill(PaletteColorSpec.rainbowGradient)
                        .overlay(
                            Capsule().fill(.white.opacity(configuration.isPressed ? 0.18 : 0.0))
                        )
                } else {
                    Capsule()
                        .fill(colors.accent.opacity(configuration.isPressed ? 0.82 : 0.92))
                }
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Secondary Liquid Glass pill button.
struct GlassPillButtonStyle: ButtonStyle {
    var fullWidth: Bool = false

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .foregroundStyle(themeManager.colors.primaryText)
            .glassEffect(themeManager.interactiveGlass, in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Toast banner rendered with Liquid Glass at the bottom of the window (like Adw.ToastOverlay).
struct LiquidGlassToastBanner: View {
    let message: String
    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(themeManager.colors.accent)
            Text(message)
                .font(.callout.weight(.medium))
                .foregroundStyle(themeManager.colors.primaryText)
                .lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassEffect(themeManager.barGlass, in: .capsule)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
