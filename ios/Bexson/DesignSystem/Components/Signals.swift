import SwiftUI

// MARK: - Avatar

/// Round initial in the person's tint, or their photo when one is uploaded.
struct Avatar: View {
    let name: String
    let tint: PersonTint
    var size: CGFloat = 24
    var imageURL: URL? = nil
    var ring: Color? = nil

    var body: some View {
        ZStack {
            Circle().fill(tint.background)
            Text(String(name.prefix(1)).uppercased())
                .font(.geist(size * 0.43, .medium, relativeTo: .caption))
                .foregroundStyle(tint.foreground)
                .minimumScaleFactor(0.5)
            if let imageURL {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    }
                }
                .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if let ring { Circle().stroke(ring, lineWidth: size > 22 ? 2 : 1.5) }
        }
    }
}

/// Avatar for a family member; looks up their signed photo URL from the environment.
struct PersonAvatar: View {
    let person: Person
    var size: CGFloat = 24
    var ring: Color? = nil
    @Environment(\.avatarURLs) private var avatarURLs

    var body: some View {
        Avatar(name: person.displayName, tint: person.tint, size: size, imageURL: avatarURLs[person.id], ring: ring)
            .accessibilityHidden(true)
    }
}

/// Dashed circle for "not assigned".
struct EmptyAvatar: View {
    var size: CGFloat = 26

    var body: some View {
        Circle()
            .strokeBorder(Color.bxMuted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
            .frame(width: size, height: size)
    }
}

private struct AvatarURLsKey: EnvironmentKey {
    static let defaultValue: [UUID: URL] = [:]
}

extension EnvironmentValues {
    /// False for pages covered by another page (and Home while a page is open):
    /// they stay mounted to keep their state, but stop timers, polling and animations.
    @Entry var isPageActive: Bool = true

    var avatarURLs: [UUID: URL] {
        get { self[AvatarURLsKey.self] }
        set { self[AvatarURLsKey.self] = newValue }
    }
}

// MARK: - Due chip

/// Mono date chip: overdue (red), today (yellow), next (orange tint), or plain.
struct DueChip: View {
    enum Kind { case overdue, today, next, plain }

    let text: String
    let kind: Kind

    var body: some View {
        Text(text)
            .font(.geistMono(kind == .next ? 11 : 12, relativeTo: .caption))
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .plain ? 0 : 6)
            .padding(.vertical, 1)
            .background(background, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    private var foreground: Color {
        switch kind {
        case .overdue: .bxDueOverdue
        case .today: .bxDueToday
        case .next: .bxAccentTintText
        case .plain: .bxMuted
        }
    }

    private var background: Color {
        switch kind {
        case .overdue: .bxDueOverdueBg
        case .today: .bxDueTodayBg
        case .next: .bxAccentTint
        case .plain: .clear
        }
    }
}

// MARK: - Check ring

/// 44pt button around a 22pt ring; done state is an orange disc with a check.
struct CheckRing: View {
    let isDone: Bool
    var emphasized: Bool = true
    var diameter: CGFloat = 22
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isDone {
                    Circle().fill(Color.bxAccent).frame(width: 20, height: 20)
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(hex: 0xFFFDFA))
                } else {
                    Circle()
                        .strokeBorder(emphasized ? Color.bxInk72 : Color.bxMuted, lineWidth: 1.5)
                        .frame(width: diameter, height: diameter)
                }
            }
            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "Mark not done: \(title)" : "Mark done: \(title)")
    }
}

// MARK: - Citation badge

/// Small orange-tint number for a source.
struct CiteBadge: View {
    let n: Int
    var size: CGFloat = 18

    var body: some View {
        Text("\(n)")
            .font(.geistMono(size > 16 ? 11 : 10, .medium, relativeTo: .caption2))
            .foregroundStyle(Color.bxAccentTintText)
            .padding(.horizontal, 5)
            .frame(minWidth: size, minHeight: size)
            .background(Color.bxAccentTint, in: Capsule())
    }
}

// MARK: - Bexson mark

/// Orange rounded square with a dark dot: Bexson's avatar in Chat.
struct BexsonMark: View {
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(Color.bxAccent)
            .frame(width: size, height: size)
            .overlay(Circle().fill(Color.black.opacity(0.6)).frame(width: size * 0.4, height: size * 0.4))
            .accessibilityHidden(true)
    }
}

// MARK: - List icon

/// Colored rounded square with the list's shape glyph.
struct ListIcon: View {
    let color: Color
    let shape: ListShape
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(color)
            .frame(width: size, height: size)
            .overlay(ListGlyph(shape: shape).fill(Color.black.opacity(0.6)).frame(width: size * 0.45, height: size * 0.45))
            .accessibilityHidden(true)
    }
}

enum ListShape: String, CaseIterable, Sendable {
    case circle, diamond, triangle, square
}

struct ListGlyph: Shape {
    let shape: ListShape

    func path(in rect: CGRect) -> Path {
        switch shape {
        case .circle:
            return Path(ellipseIn: rect)
        case .square:
            return Path(roundedRect: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1), cornerRadius: rect.width * 0.1)
        case .diamond:
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
            return p
        case .triangle:
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.05))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - rect.height * 0.05))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - rect.height * 0.05))
            p.closeSubpath()
            return p
        }
    }
}

/// Five-point star used for "Today" (yellow).
struct TodayStar: View {
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: size * 0.82))
            .foregroundStyle(Color.bxToday)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
