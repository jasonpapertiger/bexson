import SwiftUI

/// 8pt grid, 24pt page margin, 44pt tap targets.
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let page: CGFloat = 24
    static let tapTarget: CGFloat = 44
    static let topBarHeight: CGFloat = 52
}

enum Radius {
    static let chip: CGFloat = 4
    static let listIcon: CGFloat = 5
    static let group: CGFloat = 14
    static let card: CGFloat = 18
    static let composer: CGFloat = 20
    static let dialog: CGFloat = 24
}

/// 120 ms fills, 240 ms ease-out for the sidebar and sheets. No bounce.
/// With Reduce Motion, movement becomes a short fade.
enum Motion {
    static let fill = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.12)
    static let sheet = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)
    /// Page push / back.
    static let push = Animation.timingCurve(0.25, 0.9, 0.3, 1, duration: 0.34)
    static let dim = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2)

    static func sheet(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.12) : sheet
    }
}

/// Light / Dark / System, stored per device.
enum AppearanceSetting: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
