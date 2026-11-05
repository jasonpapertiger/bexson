import SwiftUI

// MARK: - Shadows

extension View {
    /// The quiet "pill" edge: a 1pt ring plus a 1pt drop (tokens: --pill).
    func bxPill<S: Shape>(_ shape: S) -> some View {
        overlay(shape.stroke(Color.bxPillRing, lineWidth: 1))
            .shadow(color: .bxPillShadow, radius: 1, y: 1)
    }

    /// Floating controls (Chat, +): 0 10 30 (tokens: --float).
    func bxFloat() -> some View {
        shadow(color: .bxFloatShadow, radius: 15, y: 10)
    }

    /// Soft lift for cards: 0 8 24.
    func bxCardLift() -> some View {
        shadow(color: .bxCardShadow, radius: 12, y: 8)
    }
}

// MARK: - Card

/// Surface card with the pill edge and a soft lift (greeting card, to-do card, question card).
struct Card<Content: View>: View {
    var radius: CGFloat = Radius.composer
    var padding: EdgeInsets = EdgeInsets(top: 20, leading: 20, bottom: 18, trailing: 20)
    var lifted: Bool = true
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .bxPill(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .modifier(OptionalLift(enabled: lifted))
    }
}

private struct OptionalLift: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.bxCardLift() } else { content }
    }
}

// MARK: - Section header

/// 17pt medium title, optional mono trailing text, thin rule below.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .bxType(.section)
                    .foregroundStyle(Color.bxInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                trailing
            }
            .padding(.bottom, 8)
            Hairline()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = EmptyView()
    }
}

extension SectionHeader where Trailing == SectionHeaderDetail {
    init(title: String, detail: String, chevron: Bool = false) {
        self.title = title
        self.trailing = SectionHeaderDetail(text: detail, chevron: chevron)
    }
}

struct SectionHeaderDetail: View {
    let text: String
    var chevron: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Text(text).bxType(.meta).foregroundStyle(Color.bxMuted)
            if chevron { Chevron() }
        }
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.bxMuted)
            .accessibilityHidden(true)
    }
}

/// One hairline separates groups.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.bxLine).frame(height: 1).accessibilityHidden(true)
    }
}

// MARK: - Top bar

/// 52pt bar: sidebar button left, optional title, optional trailing control.
struct TopBar<Trailing: View>: View {
    var title: String?
    let onSidebar: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            SidebarButton(action: onSidebar)
            if let title {
                Text(title)
                    .font(.geist(17, .medium, relativeTo: .headline))
                    .foregroundStyle(Color.bxInk)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 16)
        .frame(minHeight: Spacing.topBarHeight)
    }
}

extension TopBar where Trailing == EmptyView {
    init(title: String? = nil, onSidebar: @escaping () -> Void) {
        self.title = title
        self.onSidebar = onSidebar
        self.trailing = EmptyView()
    }
}

/// Fades content into the page background behind floating controls.
struct BottomFade: View {
    var height: CGFloat = 130

    var body: some View {
        LinearGradient(
            stops: [.init(color: Color.bxBg.opacity(0), location: 0), .init(color: .bxBg, location: 0.45)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
