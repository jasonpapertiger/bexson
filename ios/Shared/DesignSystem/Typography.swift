import SwiftUI

/// Geist for words, Geist Mono for times, tags and labels.
/// Weights 400 and 500; 600 only for the next event or the most urgent to-do.
/// Every size scales with Dynamic Type via `relativeTo:`.
enum GeistWeight: Sendable {
    case regular, medium, semibold

    var sansName: String {
        switch self {
        case .regular: "Geist-Regular"
        case .medium: "Geist-Medium"
        case .semibold: "Geist-SemiBold"
        }
    }

    var monoName: String {
        switch self {
        case .regular: "GeistMono-Regular"
        case .medium: "GeistMono-Medium"
        case .semibold: "GeistMono-SemiBold"
        }
    }
}

extension Font {
    static func geist(_ size: CGFloat, _ weight: GeistWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.sansName, size: size, relativeTo: style)
    }

    static func geistMono(_ size: CGFloat, _ weight: GeistWeight = .regular, relativeTo style: Font.TextStyle = .caption) -> Font {
        .custom(weight.monoName, size: size, relativeTo: style)
    }
}

/// Named type styles from design/tokens.json.
enum BXType: Sendable {
    /// 30 / 500, tracking -0.025em
    case greeting
    /// 24 / 500, tracking -0.02em
    case next
    /// 18–20 / 400
    case item
    /// 17 / 400, line height 1.55
    case body
    /// 16 / 400, chat messages
    case message
    /// 17 / 500, section headers
    case section
    /// 15 / 400, secondary lines
    case secondary
    /// Mono 12, metadata ("Nov 12 · For Theo")
    case meta
    /// Mono 11, uppercase, tracking 0.08em
    case label

    var font: Font {
        switch self {
        case .greeting: .geist(30, .medium, relativeTo: .largeTitle)
        case .next: .geist(24, .medium, relativeTo: .title2)
        case .item: .geist(18, .regular, relativeTo: .title3)
        case .body: .geist(17, .regular, relativeTo: .body)
        case .message: .geist(16, .regular, relativeTo: .body)
        case .section: .geist(17, .medium, relativeTo: .headline)
        case .secondary: .geist(15, .regular, relativeTo: .subheadline)
        case .meta: .geistMono(12, .regular, relativeTo: .caption)
        case .label: .geistMono(11, .regular, relativeTo: .caption2)
        }
    }

    var tracking: CGFloat {
        switch self {
        case .greeting: -0.75
        case .next: -0.48
        case .item: -0.27
        case .section: -0.17
        case .label: 0.88
        default: 0
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .body: 5
        case .message: 4
        default: 0
        }
    }
}

extension View {
    /// Applies a Bexson type style (font, tracking, line spacing).
    func bxType(_ style: BXType) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
            .textCase(style == .label ? .uppercase : nil)
    }
}
