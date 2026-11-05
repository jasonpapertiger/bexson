import SwiftUI

/// Home menu (its own page under the page stack): Today, Calendar, Chat, lists with counts, family, settings, + new list.
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    @State private var search = ""
    @State private var isCreatingList = false
    @State private var newListName = ""
    @State private var newListColor: ListColor = .purple
    @State private var newListShared = true
    @FocusState private var newListFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
                .padding(.horizontal, 16)
                .padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    mainGroup
                    SidebarLabel("Lists")
                    listsGroup
                    if isCreatingList {
                        newListOptions
                        compactFamilyLink
                    } else {
                        SidebarLabel("Family")
                        familyGroup
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Home")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 2) {
            Text("Bexson")
                .font(.geist(20, .medium, relativeTo: .title3))
                .tracking(-0.2)
                .foregroundStyle(Color.bxInk)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { router.go(.settings) } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(Color.bxInk72)
                    .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            PlusButton(label: isCreatingList ? "Cancel new list" : "New list") {
                withAnimation(Motion.sheet) {
                    isCreatingList.toggle()
                    newListName = ""
                }
                newListFocused = isCreatingList
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.top, 6)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.bxMuted)
                .accessibilityHidden(true)
            TextField("Search the family notebook", text: $search)
                .font(.geist(16, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
                .submitLabel(.search)
                .onSubmit {
                    let query = search.trimmingCharacters(in: .whitespaces)
                    guard !query.isEmpty else { return }
                    search = ""
                    router.openChat(draft: query)
                }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
        .background(Color.bxSurface, in: Capsule())
        .bxPill(Capsule())
    }

    // MARK: Groups

    private var mainGroup: some View {
        SidebarGroup {
            SidebarRow(isCurrent: router.route == .today, action: { router.go(.today) }) {
                TodayStar()
            } title: { Text("Today") } trailing: {
                if !model.dueNow.isEmpty { SidebarCount("\(model.dueNow.count)") }
            }
            SidebarDivider()
            SidebarRow(isCurrent: router.route == .calendar, action: { router.go(.calendar) }) {
                Image(systemName: "calendar").font(.system(size: 19)).foregroundStyle(Color.bxInk)
            } title: { Text("Calendar") } trailing: { EmptyView() }
            SidebarDivider()
            SidebarRow(isCurrent: router.route == .chat || router.route == .questions,
                       action: { router.go(model.openQuestions.isEmpty ? .chat : .questions) }) {
                Image(systemName: "bubble.left.fill").font(.system(size: 18)).foregroundStyle(Color.bxInk)
            } title: { Text("Chat") } trailing: {
                if !model.openQuestions.isEmpty { QuestionBadge(count: model.openQuestions.count) }
            }
        }
    }

    private var listsGroup: some View {
        SidebarGroup {
            ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, list in
                if index > 0 { SidebarDivider() }
                SidebarRow(isCurrent: router.route == .list(list.id), action: { router.go(.list(list.id)) }) {
                    ListIcon(color: list.swatch, shape: list.glyph).padding(.horizontal, 1)
                } title: { Text(list.name) } trailing: {
                    SidebarCount("\(model.openTodos(in: list.id).count)")
                }
            }
            if isCreatingList {
                if !model.lists.isEmpty { SidebarDivider() }
                HStack(spacing: 14) {
                    ListIcon(color: newListColor.color, shape: ListShape.allCases[model.lists.count % 4]).padding(.horizontal, 1)
                    TextField("List name", text: $newListName)
                        .font(.geist(17, relativeTo: .body))
                        .foregroundStyle(Color.bxInk)
                        .focused($newListFocused)
                        .submitLabel(.done)
                        .onSubmit(createList)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color.bxSurface)
            }
            if model.lists.isEmpty && !isCreatingList {
                Text("No lists yet")
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
            }
        }
    }

    private var newListOptions: some View {
        VStack(spacing: 8) {
            HStack {
                ForEach(ListColor.allCases) { color in
                    Button { newListColor = color } label: {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(color.color)
                            .frame(width: 22, height: 22)
                            .frame(width: 36, height: 36)
                            .background {
                                if color == newListColor {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.bxHover)
                                    RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.bxInk, lineWidth: 1.5)
                                }
                            }
                            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.name)
                    .accessibilityAddTraits(color == newListColor ? .isSelected : [])
                    if color != ListColor.allCases.last { Spacer(minLength: 0) }
                }
            }
            SegmentedPills(
                options: [(true, "Shared with \(model.otherParent?.displayName ?? "family")"), (false, "Just me")],
                selection: $newListShared
            )
            .accessibilityLabel("Who can see this list")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        .shadow(color: .bxCardShadow, radius: 15, y: 10)
        .padding(.top, 6)
        .transition(.opacity)
    }

    private var compactFamilyLink: some View {
        Button {
            if let first = model.people.first { router.go(.person(first.id)) }
        } label: {
            HStack {
                Text("Family").bxType(.label).foregroundStyle(Color.bxMuted)
                Spacer()
                Text("\(model.people.count) people ›").bxType(.meta).foregroundStyle(Color.bxMuted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    private var familyGroup: some View {
        SidebarGroup {
            ForEach(Array(model.people.enumerated()), id: \.element.id) { index, person in
                if index > 0 { SidebarDivider(inset: 52) }
                SidebarRow(isCurrent: router.route == .person(person.id), action: { router.go(.person(person.id)) }) {
                    PersonAvatar(person: person, size: 24)
                } title: { Text(person.displayName) } trailing: {
                    SidebarCount(person.roleLine)
                }
            }
        }
    }

    private func createList() {
        let name = newListName
        let color = newListColor
        let shared = newListShared
        Task {
            if let list = await model.createList(name: name, color: color, shared: shared) {
                isCreatingList = false
                newListName = ""
                router.go(.list(list.id))
            }
        }
    }
}

// MARK: - Pieces

private struct SidebarGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.bxGroup, in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    }
}

private struct SidebarRow<Icon: View, Title: View, Trailing: View>: View {
    let isCurrent: Bool
    let action: () -> Void
    @ViewBuilder var icon: Icon
    @ViewBuilder var title: Title
    @ViewBuilder var trailing: Trailing

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                icon.frame(width: 22, height: 22).accessibilityHidden(true)
                title
                    .font(.geist(17, isCurrent ? .medium : .regular, relativeTo: .body))
                    .foregroundStyle(Color.bxInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle())
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct SidebarRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.bxHover : .clear)
            .animation(Motion.fill, value: configuration.isPressed)
    }
}

private struct SidebarDivider: View {
    var inset: CGFloat = 50
    var body: some View {
        Rectangle().fill(Color.bxLine).frame(height: 1).padding(.leading, inset).accessibilityHidden(true)
    }
}

private struct SidebarCount: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.geistMono(14, relativeTo: .subheadline)).foregroundStyle(Color.bxMuted)
    }
}

private struct SidebarLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).bxType(.label).foregroundStyle(Color.bxMuted)
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Orange-tint "2 questions" badge.
struct QuestionBadge: View {
    let count: Int
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Color.bxAccent).frame(width: 6, height: 6)
            Text(count == 1 ? "1 question" : "\(count) questions")
                .font(.geistMono(12, relativeTo: .caption))
        }
        .foregroundStyle(Color.bxAccentTintText)
        .padding(.leading, 7)
        .padding(.trailing, 8)
        .padding(.vertical, 2)
        .background(Color.bxAccentTint, in: Capsule())
    }
}

/// Two-option segmented control in the Quiet Light style.
struct SegmentedPills<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let (value, title) = options[index]
                let selected = value == selection
                Button { selection = value } label: {
                    Text(title)
                        .font(.geist(14, selected ? .medium : .regular, relativeTo: .subheadline))
                        .foregroundStyle(selected ? Color.bxInk : Color.bxInk72)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selected { Capsule().fill(Color.bxSurface).bxPill(Capsule()) }
                        }
                        .frame(minHeight: Spacing.tapTarget - 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.bxDeep, in: Capsule())
    }
}

#Preview("Sidebar · Light") {
    PreviewHost { SidebarView().frame(width: 326).background(Color.bxBg) }
}

#Preview("Sidebar · Dark") {
    PreviewHost(scheme: .dark) { SidebarView().frame(width: 326).background(Color.bxBg) }
}
