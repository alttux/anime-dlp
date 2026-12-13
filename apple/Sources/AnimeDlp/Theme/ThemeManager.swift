#if os(macOS)
import AppKit
#endif
import Combine
import SwiftUI

enum AppThemeOption: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Системная"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }
}

enum AppPaletteOption: String, CaseIterable, Identifiable {
    case system = "system"
    case gruvbox = "gruvbox"
    case catppuccin = "catppuccin"
    case monokai = "monokai"
    case tokyoNight = "tokyo_night"
    case lgbtq = "lgbtq"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Системная"
        case .gruvbox: return "Gruvbox"
        case .catppuccin: return "Catppuccin"
        case .monokai: return "Monokai"
        case .tokyoNight: return "Tokyo Night"
        case .lgbtq: return "LGBTQ"
        }
    }
}

struct PaletteColorSpec: Equatable {
    let isSystem: Bool
    let isRainbowButton: Bool
    let accent: Color
    let accentForeground: Color
    let windowBackground: Color
    let viewBackground: Color
    let cardBackground: Color
    let headerTint: Color
    let primaryText: Color
    let secondaryText: Color

    static let rainbowGradient = LinearGradient(
        colors: [
            Color(hex: 0xE40303),
            Color(hex: 0xFF8C00),
            Color(hex: 0xFFED00),
            Color(hex: 0x008026),
            Color(hex: 0x24408E),
            Color(hex: 0x732982),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    static func resolve(palette: AppPaletteOption, isDark: Bool) -> PaletteColorSpec {
        switch palette {
        case .system:
            #if os(macOS)
            let winBg = Color(nsColor: .windowBackgroundColor)
            let viewBg = Color(nsColor: .underPageBackgroundColor)
            let cardBg = Color(nsColor: .controlBackgroundColor)
            #else
            let winBg = Color(uiColor: .systemBackground)
            let viewBg = Color(uiColor: .systemGroupedBackground)
            let cardBg = Color(uiColor: .secondarySystemGroupedBackground)
            #endif
            return PaletteColorSpec(
                isSystem: true,
                isRainbowButton: false,
                accent: .accentColor,
                accentForeground: .white,
                windowBackground: winBg,
                viewBackground: viewBg,
                cardBackground: cardBg,
                headerTint: .clear,
                primaryText: isDark ? Color(white: 0.96) : Color(white: 0.10),
                secondaryText: isDark ? Color(white: 0.68) : Color(white: 0.40)
            )

        case .gruvbox:
            if isDark {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0xFE8019),
                    accentForeground: Color(hex: 0x282828),
                    windowBackground: Color(hex: 0x282828),
                    viewBackground: Color(hex: 0x1D2021),
                    cardBackground: Color(hex: 0x3C3836),
                    headerTint: Color(hex: 0x32302F).opacity(0.45),
                    primaryText: Color(hex: 0xEBDBB2),
                    secondaryText: Color(hex: 0xBDAE93)
                )
            } else {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0xAF3A03),
                    accentForeground: Color(hex: 0xFBF1C7),
                    windowBackground: Color(hex: 0xFBF1C7),
                    viewBackground: Color(hex: 0xF9F5D7),
                    cardBackground: Color(hex: 0xEBDBB2),
                    headerTint: Color(hex: 0xF2E5BC).opacity(0.45),
                    primaryText: Color(hex: 0x3C3836),
                    secondaryText: Color(hex: 0x665C54)
                )
            }

        case .catppuccin:
            if isDark {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0xCBA6F7),
                    accentForeground: Color(hex: 0x11111B),
                    windowBackground: Color(hex: 0x1E1E2E),
                    viewBackground: Color(hex: 0x181825),
                    cardBackground: Color(hex: 0x313244),
                    headerTint: Color(hex: 0x181825).opacity(0.45),
                    primaryText: Color(hex: 0xCDD6F4),
                    secondaryText: Color(hex: 0xA6ADC8)
                )
            } else {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0x8839EF),
                    accentForeground: .white,
                    windowBackground: Color(hex: 0xEFF1F5),
                    viewBackground: Color(hex: 0xE6E9EF),
                    cardBackground: Color(hex: 0xCCD0DA),
                    headerTint: Color(hex: 0xE6E9EF).opacity(0.45),
                    primaryText: Color(hex: 0x4C4F69),
                    secondaryText: Color(hex: 0x6C6F85)
                )
            }

        case .monokai:
            if isDark {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0xA6E22E),
                    accentForeground: Color(hex: 0x272822),
                    windowBackground: Color(hex: 0x272822),
                    viewBackground: Color(hex: 0x1E1F1C),
                    cardBackground: Color(hex: 0x3E3D32),
                    headerTint: Color(hex: 0x1E1F1C).opacity(0.45),
                    primaryText: Color(hex: 0xF8F8F2),
                    secondaryText: Color(hex: 0xA6A28C)
                )
            } else {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0xF92672),
                    accentForeground: .white,
                    windowBackground: Color(hex: 0xFAFAFA),
                    viewBackground: Color(hex: 0xF0F0F0),
                    cardBackground: Color(hex: 0xE6E6E6),
                    headerTint: Color(hex: 0xF0F0F0).opacity(0.45),
                    primaryText: Color(hex: 0x2D2A2E),
                    secondaryText: Color(hex: 0x6E6B6E)
                )
            }

        case .tokyoNight:
            if isDark {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0x7AA2F7),
                    accentForeground: Color(hex: 0x15161E),
                    windowBackground: Color(hex: 0x1A1B26),
                    viewBackground: Color(hex: 0x16161E),
                    cardBackground: Color(hex: 0x24283B),
                    headerTint: Color(hex: 0x16161E).opacity(0.45),
                    primaryText: Color(hex: 0xC0CAF5),
                    secondaryText: Color(hex: 0x9AA5CE)
                )
            } else {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: false,
                    accent: Color(hex: 0x2E7DE9),
                    accentForeground: .white,
                    windowBackground: Color(hex: 0xE1E2E7),
                    viewBackground: Color(hex: 0xD5D6DB),
                    cardBackground: Color(hex: 0xC8CCD6),
                    headerTint: Color(hex: 0xD5D6DB).opacity(0.45),
                    primaryText: Color(hex: 0x343B58),
                    secondaryText: Color(hex: 0x565F89)
                )
            }

        case .lgbtq:
            if isDark {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: true,
                    accent: Color(hex: 0xE55EA0),
                    accentForeground: .white,
                    windowBackground: Color(hex: 0x1C1926),
                    viewBackground: Color(hex: 0x15121F),
                    cardBackground: Color(hex: 0x2E283F),
                    headerTint: Color(hex: 0xE55EA0).opacity(0.22),
                    primaryText: Color(hex: 0xF7F4FC),
                    secondaryText: Color(hex: 0xC8BFE0)
                )
            } else {
                return PaletteColorSpec(
                    isSystem: false,
                    isRainbowButton: true,
                    accent: Color(hex: 0xD02476),
                    accentForeground: .white,
                    windowBackground: Color(hex: 0xFBF9FD),
                    viewBackground: Color(hex: 0xF3EEF8),
                    cardBackground: Color(hex: 0xE9E0F3),
                    headerTint: Color(hex: 0xD02476).opacity(0.18),
                    primaryText: Color(hex: 0x271E33),
                    secondaryText: Color(hex: 0x5E4F73)
                )
            }
        }
    }
}

@MainActor
final class ThemeManager: ObservableObject {
    @Published var theme: AppThemeOption = .system {
        didSet { applyNSAppearance() }
    }
    @Published var palette: AppPaletteOption = .system
    @Published private(set) var systemIsDark: Bool = true

    private var appearanceObserver: NSKeyValueObservation?

    init() {
        #if os(macOS)
        refreshSystemDarkState()
        appearanceObserver = NSApp?.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshSystemDarkState()
            }
        }
        #endif
    }

    func attachAppAppearanceObserverIfNeeded() {
        #if os(macOS)
        guard appearanceObserver == nil, let app = NSApp else { return }
        refreshSystemDarkState()
        appearanceObserver = app.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshSystemDarkState()
            }
        }
        applyNSAppearance()
        #endif
    }

    func updateSystemColorScheme(_ scheme: ColorScheme) {
        let isDark = (scheme == .dark)
        if systemIsDark != isDark {
            systemIsDark = isDark
        }
    }

    func sync(from settings: SettingsDTO) {
        self.theme = AppThemeOption(rawValue: settings.theme) ?? .system
        self.palette = AppPaletteOption(rawValue: settings.palette) ?? .system
        applyNSAppearance()
    }

    var preferredColorScheme: ColorScheme? {
        switch theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var effectiveIsDark: Bool {
        switch theme {
        case .light: return false
        case .dark: return true
        case .system: return systemIsDark
        }
    }

    var colors: PaletteColorSpec {
        PaletteColorSpec.resolve(palette: palette, isDark: effectiveIsDark)
    }

    var barGlass: Glass {
        let spec = colors
        if spec.isSystem {
            return .regular
        }
        return .regular.tint(spec.headerTint)
    }

    var interactiveGlass: Glass {
        let spec = colors
        if spec.isSystem {
            return .regular.interactive()
        }
        return .regular.tint(spec.headerTint).interactive()
    }

    var accentGlass: Glass {
        let spec = colors
        return .regular.tint(spec.accent.opacity(0.65)).interactive()
    }

    private func refreshSystemDarkState() {
        #if os(macOS)
        guard let app = NSApp else { return }
        let best = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        systemIsDark = (best == .darkAqua)
        #endif
    }

    func applyNSAppearance() {
        #if os(macOS)
        guard let app = NSApp else { return }
        switch theme {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
        refreshSystemDarkState()
        #endif
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
