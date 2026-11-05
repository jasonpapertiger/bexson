import SwiftUI
import UIKit

/// Bexson color tokens (design/tokens.json, draft 4). Every token adapts to light and dark.
/// Paper is never pure white and charcoal is never pure black.
extension Color {
    // Surfaces
    static let bxBg = Color(light: 0xFAF9F7, dark: 0x1C1C1A)
    static let bxSurface = Color(light: 0xFFFDFA, dark: 0x252523)
    static let bxDeep = Color(light: 0xF0EFEA, dark: 0x2C2B29)
    static let bxGroup = Color(light: 0xF2F1EC, dark: 0x242422)

    // Text and lines
    static let bxInk = Color(light: 0x191917, dark: 0xEDEBE6)
    static let bxInk72 = Color(light: 0x191917, dark: 0xEDEBE6, alpha: 0.72)
    static let bxMuted = Color(light: 0x6E6B64, dark: 0xA3A097)
    static let bxLine = Color(light: 0xE4E2DC, dark: 0x33322F)
    static let bxHover = Color(light: 0x191917, lightAlpha: 0.055, dark: 0xEDEBE6, darkAlpha: 0.08)
    static let bxOnInk = Color(light: 0xFFFDFA, dark: 0x1C1C1A)

    // Accent (orange with ink labels)
    static let bxAccent = Color(hex: 0xF05A28)
    static let bxOnAccent = Color(hex: 0x191917)
    static let bxAccentTint = Color(light: 0xFDE4D8, dark: 0x3D2117)
    static let bxAccentTintText = Color(light: 0xA33A12, dark: 0xFF9A70)
    static let bxAccentText = Color(light: 0xC2410C, dark: 0xFF8A5C)

    // Today (yellow star)
    static let bxToday = Color(hex: 0xE3C042)
    static let bxTomorrow = Color(hex: 0xEE8B3B)

    // Due signals
    static let bxDueOverdueBg = Color(light: 0xF8DFDD, dark: 0x3F2220)
    static let bxDueOverdue = Color(light: 0xA8322C, dark: 0xF1A9A3)
    static let bxDueTodayBg = Color(light: 0xFBF1C7, dark: 0x3A3218)
    static let bxDueToday = Color(light: 0x6E5300, dark: 0xF0D77A)

    // Overlays and shadows
    static let bxScrim = Color(light: 0x191917, lightAlpha: 0.32, dark: 0x000000, darkAlpha: 0.5)
    static let bxSheetScrim = Color(light: 0x191917, lightAlpha: 0.45, dark: 0x000000, darkAlpha: 0.65)
    static let bxPillRing = Color(light: 0x191917, lightAlpha: 0.06, dark: 0xEDEBE6, darkAlpha: 0.08)
    static let bxPillShadow = Color(light: 0x191917, lightAlpha: 0.06, dark: 0x000000, darkAlpha: 0)
    static let bxFloatShadow = Color(light: 0x191917, lightAlpha: 0.18, dark: 0x000000, darkAlpha: 0.5)
    static let bxCardShadow = Color(light: 0x191917, lightAlpha: 0.06, dark: 0x000000, darkAlpha: 0.25)
}

/// List identity colors, in picker order.
enum ListColor: String, CaseIterable, Identifiable, Sendable {
    case teal = "#5CBFA6", orange = "#EE8B3B", blue = "#4F86E0", pink = "#D065C9", purple = "#7B6AE0", green = "#A9C740"

    var id: String { rawValue }
    var color: Color { Color(hexString: rawValue) ?? .bxAccent }
    var name: String {
        switch self {
        case .teal: "Teal"
        case .orange: "Orange"
        case .blue: "Blue"
        case .pink: "Pink"
        case .purple: "Purple"
        case .green: "Green"
        }
    }
}

/// Avatar tints per person (background, text). Index comes from `people.color_key`.
enum PersonTint: Int, CaseIterable, Sendable {
    case sand = 0, mint, sky, rose

    var background: Color {
        switch self {
        case .sand: Color(light: 0xF6E6D5, dark: 0x53422F)
        case .mint: Color(light: 0xD5F6E6, dark: 0x2F5342)
        case .sky: Color(light: 0xD5E6F6, dark: 0x2F4253)
        case .rose: Color(light: 0xF6D5E6, dark: 0x533242)
        }
    }

    var foreground: Color {
        switch self {
        case .sand: Color(light: 0x6F4D2A, dark: 0xEDD1B6)
        case .mint: Color(light: 0x2A6F4D, dark: 0xB6EDD1)
        case .sky: Color(light: 0x2A4D6F, dark: 0xB6D1ED)
        case .rose: Color(light: 0x6F2A4D, dark: 0xEDB6D1)
        }
    }

    init(key: Int) {
        self = PersonTint(rawValue: ((key % 4) + 4) % 4) ?? .sand
    }
}

// MARK: - Helpers

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: alpha))
    }

    init(light: UInt32, dark: UInt32, alpha: Double = 1) {
        self.init(light: light, lightAlpha: alpha, dark: dark, darkAlpha: alpha)
    }

    init(light: UInt32, lightAlpha: Double, dark: UInt32, darkAlpha: Double) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }

    /// "#RRGGBB"
    init?(hexString: String) {
        let trimmed = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard trimmed.count == 6, let value = UInt32(trimmed, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
