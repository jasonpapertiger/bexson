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
    @State private var showsAddMenu = false
    @AppStorage("home.familyCollapsed") private var familyCollapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            searchField
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .allowsHitTesting(!isCreatingList)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    mainGroup
                        .allowsHitTesting(!isCreatingList)
                    SidebarLabel("Lists")
                    listsGroup
                    if isCreatingList {
                        newListOptions
                        compactFamilyLink
                    } else {
                        CollapsibleLabel(title: "Family", isCollapsed: $familyCollapsed)
                        if !familyCollapsed {
                            familyGroup
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
        }
        // While a new list is being made, tapping anywhere outside the form cancels it.
        // (Taps on the form itself are claimed by the form, so they don't get here.)
        .contentShape(Rectangle())
        // Only listens while the form is open, so it never slows down taps on Home's rows.
        .gesture(TapGesture().onEnded { cancelNewList() }, including: isCreatingList ? .all : .subviews)
        .onChange(of: router.isHome) { _, isHome in if !isHome { cancelNewList() } }
        .overlay(alignment: .topTrailing) { addMenuLayer }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Home")
    }

    // MARK: + menu

    @ViewBuilder
    private var addMenuLayer: some View {
        if showsAddMenu {
            ZStack(alignment: .topTrailing) {
                Color.bxSheetScrim
                    .ignoresSafeArea()
                    .onTapGesture { closeAddMenu() }
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)

                VStack(alignment: .leading, spacing: 0) {
                    AddMenuItem(icon: "checkmark.circle", title: "New to-do",
                                detail: "Add a to-do to \(model.lists.first?.name ?? "a list").") {
                        closeAddMenu()
                        guard let list = model.lists.first else { return }
                        router.newTodoInList = list.id
                        router.go(.list(list.id))
                    }
                    .disabled(model.lists.isEmpty)
                    AddMenuItem(icon: "list.bullet", title: "New list",
                                detail: "Group to-dos for something like Groceries or School.") {
                        closeAddMenu()
                        startNewList()
                    }
                    AddMenuItem(icon: "calendar.badge.plus", title: "New event",
                                detail: "Calendars connect in the next update.") {}
                        .disabled(true)
                }
                .padding(.vertical, 8)
                .frame(width: 300)
                .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .bxPill(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .shadow(color: .bxCardShadow, radius: 20, y: 12)
                .padding(.top, 58)
                .padding(.trailing, 16)
                .transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
            }
            .transition(.opacity)
        }
    }

    private func cancelNewList() {
        guard isCreatingList else { return }
        newListFocused = false
        withAnimation(Motion.sheet) {
            isCreatingList = false
            newListName = ""
        }
    }

    private func closeAddMenu() {
        withAnimation(Motion.sheet) { showsAddMenu = false }
    }

    private func startNewList() {
        withAnimation(Motion.sheet) {
            isCreatingList = true
            newListName = ""
        }
        newListFocused = true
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
            PlusButton(label: isCreatingList ? "Cancel new list" : "Add") {
                if isCreatingList {
                    cancelNewList()
                } else {
                    withAnimation(Motion.sheet) { showsAddMenu.toggle() }
                }
            }
            .rotationEffect(.degrees(isCreatingList ? 45 : 0))
            .animation(Motion.sheet, value: isCreatingList)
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
                let dueCount = model.dueNow.count
                if dueCount > 0 { SidebarCount("\(dueCount)") }
            }
            SidebarDivider()
            SidebarRow(isCurrent: router.route == .upcoming, action: { router.go(.upcoming) }) {
                Image(systemName: "calendar.badge.clock").font(.system(size: 18)).foregroundStyle(Color.bxAccent)
            } title: { Text("Upcoming") } trailing: { EmptyView() }
            SidebarDivider()
            SidebarRow(isCurrent: router.route == .calendar, action: { router.go(.calendar) }) {
                Image(systemName: "calendar").font(.system(size: 19)).foregroundStyle(Color.bxInk)
            } title: { Text("Calendar") } trailing: { EmptyView() }
            SidebarDivider()
            SidebarRow(isCurrent: router.route == .chat || router.route == .questions,
                       action: { router.go(model.openQuestions.isEmpty ? .chat : .questions) }) {
                Image(systemName: "bubble.left.fill").font(.system(size: 18)).foregroundStyle(Color.bxInk)
            } title: { Text("Chat") } trailing: {
                if !model.openQuestions.isEmpty {
                    Text("\(model.openQuestions.count)")
                        .font(.geist(12, .semibold, relativeTo: .caption))
                        .monospacedDigit()
                        .foregroundStyle(Color.bxOnAccent)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(Color.bxAccent, in: Capsule())
                        .accessibilityLabel(model.openQuestions.count == 1 ? "1 question" : "\(model.openQuestions.count) questions")
                }
            }
        }
    }

    private var listsGroup: some View {
        let counts = model.openCountsByList
        return SidebarGroup {
            ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, list in
                if index > 0 { SidebarDivider() }
                SidebarRow(isCurrent: router.route == .list(list.id), action: { router.go(.list(list.id)) }) {
                    ListIcon(color: list.swatch, shape: list.glyph).padding(.horizontal, 1)
                } title: { Text(list.name) } trailing: {
                    SidebarCount("\(counts[list.id] ?? 0)")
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
                .contentShape(Rectangle())
                .onTapGesture { newListFocused = true }
            }
            if model.lists.isEmpty && !isCreatingList {
                Button(action: startNewList) {
                    VStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.bxOnAccent)
                            .frame(width: 36, height: 36)
                            .background(Color.bxAccent, in: Circle())
                        Text("Add your first list")
                            .font(.geist(17, .medium, relativeTo: .body))
                            .foregroundStyle(Color.bxInk)
                        Text("Lists hold to-dos, like Groceries, School or House.")
                            .font(.geist(14, relativeTo: .footnote))
                            .foregroundStyle(Color.bxMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SidebarRowStyle())
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
                        .strokeBorder(Color.bxLine, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                }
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
        .contentShape(Rectangle())
        .onTapGesture {}
        .padding(.top, 6)
        .transition(.opacity)
    }

    private var compactFamilyLink: some View {
        Button {
            // Closes the form and shows the family section.
            cancelNewList()
            withAnimation(Motion.sheet) { familyCollapsed = false }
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

/// "FAMILY ⌄" header that collapses its group. Remembered between launches.
private struct CollapsibleLabel: View {
    let title: String
    @Binding var isCollapsed: Bool

    var body: some View {
        Button {
            withAnimation(Motion.sheet) { isCollapsed.toggle() }
        } label: {
            HStack {
                Text(title).bxType(.label).foregroundStyle(Color.bxMuted)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.bxMuted)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 2)
            .frame(minHeight: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityHint(isCollapsed ? "Shows the family" : "Hides the family")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One row in Home's + menu: icon, title, one-line explanation.
private struct AddMenuItem: View {
    @Environment(\.isEnabled) private var isEnabled
    let icon: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(isEnabled ? Color.bxAccentText : Color.bxMuted)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.geist(17, .medium, relativeTo: .body))
                        .foregroundStyle(isEnabled ? Color.bxInk : Color.bxMuted)
                    Text(detail)
                        .font(.geist(14, relativeTo: .footnote))
                        .foregroundStyle(Color.bxMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle())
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
