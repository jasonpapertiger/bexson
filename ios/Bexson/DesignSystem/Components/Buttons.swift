import SwiftUI

// MARK: - Chat button

/// Floating orange pill, ink label, top-left corner pointed (radius 2), lower right.
struct ChatButton: View {
    let action: () -> Void

    static let shape = UnevenRoundedRectangle(
        topLeadingRadius: 2, bottomLeadingRadius: 27, bottomTrailingRadius: 27, topTrailingRadius: 27,
        style: .continuous
    )

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 18, weight: .regular))
                    .accessibilityHidden(true)
                Text("Chat")
                    .font(.geist(17, .medium, relativeTo: .headline))
            }
            .foregroundStyle(Color.bxOnAccent)
            .padding(.leading, 18)
            .padding(.trailing, 22)
            .frame(minHeight: 54)
            .background(Color.bxAccent, in: Self.shape)
            .contentShape(Self.shape)
            .bxFloat()
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Chat")
        .accessibilityHint("Ask Bexson or tell it something")
    }
}

// MARK: - Plus button

/// Orange circle, top right, only where adding applies. 44pt tap target around a 40pt circle.
struct PlusButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.bxOnAccent)
                .frame(width: 40, height: 40)
                .background(Color.bxAccent, in: Circle())
                .bxFloat()
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - More button

/// Surface circle with "•••", for a page's options menu. Use as a Menu label.
struct MoreButtonLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.bxInk)
            .frame(width: 40, height: 40)
            .background(Color.bxSurface, in: Circle())
            .bxPill(Circle())
            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
            .contentShape(Circle())
    }
}

// MARK: - Back button

/// Surface circle with a chevron, top left. Goes back one page (to Home from the first page).
struct BackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.bxInk)
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                .background(Color.bxSurface, in: Circle())
                .bxPill(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Back")
    }
}

// MARK: - Filter pill

/// "Everyone" / person chips. Selected = surface pill; unselected = plain text.
struct FilterPill: View {
    let title: String
    var person: Person? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let person {
                    PersonAvatar(person: person, size: 20)
                }
                Text(title)
                    .font(.geist(15, relativeTo: .subheadline))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.bxInk : Color.bxInk72)
            .padding(.leading, person == nil ? 13 : 6)
            .padding(.trailing, person == nil ? 13 : 12)
            .frame(minHeight: 34)
            .background {
                if isSelected {
                    Capsule().fill(Color.bxSurface).bxPill(Capsule())
                }
            }
            .frame(minHeight: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Small pills

/// Muted rounded pill on `deep` (date pill, "For Theo", Remove).
struct DeepPill<Label: View>: View {
    var minHeight: CGFloat = 34
    var horizontal: EdgeInsets = EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 12)
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(.geist(14, relativeTo: .subheadline))
                .foregroundStyle(Color.bxInk)
                .padding(horizontal)
                .frame(minHeight: minHeight)
                .background(Color.bxDeep, in: Capsule())
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Option buttons in question cards: the first is ink-filled, the rest surface pills.
struct OptionButton: View {
    let title: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.geist(15, .medium, relativeTo: .subheadline))
                .foregroundStyle(primary ? Color.bxOnInk : Color.bxInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background {
                    if primary {
                        Capsule().fill(Color.bxInk)
                    } else {
                        Capsule().fill(Color.bxSurface).bxPill(Capsule())
                    }
                }
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Plain orange-text button ("View 3 more", "Show less").
struct AccentTextButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.geist(14, .medium, relativeTo: .subheadline))
                .foregroundStyle(Color.bxAccentText)
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Subtle press feedback without bounce.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(Motion.fill, value: configuration.isPressed)
    }
}
