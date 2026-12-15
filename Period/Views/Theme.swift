import SwiftUI
import GaddlyUI

/// Paleta i odstępy interfejsu (czarny motyw, akcent fioletowy).
enum Theme {
    enum Colors {
        static var palette: AppAccent { AccentStore.shared.accent(for: "com.local.period") }
        static var onAccent: Color { palette.ink }
        static let background = Color(hex: 0x000000)
        static let surface = Color(hex: 0x0E0E10)
        static let elevated = Color(hex: 0x16161A)
        static let border = Color(hex: 0x232328)
        static let textPrimary = Color(hex: 0xF5F5F7)
        static let textSecondary = Color(hex: 0x8E8E93)
        static var accentLight: Color { palette.light }
        static var accent: Color { palette.base }
        static var accentDeep: Color { palette.deep }
        static let warning = Color(hex: 0xFFD60A)
        static let error = Color(hex: 0xFF453A)
    }

    static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [Colors.palette.gradientStart, Colors.accentDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    static let cardRadius: CGFloat = 16
    static let spring = Animation.spring(response: 0.4, dampingFraction: 0.82)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Karta = panel „ze szkła” z DesignKit (wspólny wygląd aplikacji).
struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.panel(padding: Theme.Spacing.l)
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
}
