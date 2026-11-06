import SwiftUI

/// Mono metadata under a to-do: "[Today] · 7:30 pm · For Theo", "Nov 12 · Not assigned", "No date".
struct TodoMetaLine: View {
    @Environment(AppModel.self) private var model
    let todo: Todo
    var showsUnassigned = true

    var body: some View {
        let state = DateText.dueState(todo.due)
        let rest = restText(state: state)
        HStack(spacing: 0) {
            if todo.isDone {
                Text(doneText)
            } else {
                if let due = todo.due, state == .overdue || state == .today {
                    DueChip(text: DateText.relativeDay(due), kind: state == .overdue ? .overdue : .today)
                    if !rest.isEmpty { Text(" · ") }
                }
                if !rest.isEmpty { Text(rest) }
            }
        }
        .font(.geistMono(12, relativeTo: .caption))
        .foregroundStyle(Color.bxMuted)
        .lineLimit(1)
    }

    private func restText(state: DateText.DueState) -> String {
        var parts: [String] = []
        switch state {
        case .later: if let due = todo.due { parts.append(DateText.relativeDay(due)) }
        case .none: parts.append("No date")
        default: break
        }
        if let remind = todo.remindAt { parts.append(DateText.time(remind)) }
        let about = todo.aboutIDs.compactMap { model.person($0)?.displayName }
        if about.count == 1 { parts.append("For \(about[0])") }
        if about.count > 1 { parts.append("With \(DateText.list(about))") }
        if showsUnassigned, todo.assigneeID == nil, state != .none { parts.append("Not assigned") }
        return parts.joined(separator: " · ")
    }

    private var doneText: String {
        guard let doneAt = todo.doneAt else { return "Done" }
        let when = Calendar.current.isDateInToday(doneAt) ? DateText.time(doneAt) : DateText.relativeDay(doneAt)
        let who = model.people.first { $0.authUserID != nil && $0.authUserID == todo.doneBy }?.displayName
        return ["Done \(when)", who].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A closed to-do in a list.
struct TodoRow: View {
    @Environment(AppModel.self) private var model
    let todo: Todo
    var emphasized = false
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            CheckRing(isDone: todo.isDone, emphasized: emphasized || todo.isDone, title: todo.title) {
                withAnimation(Motion.sheet) { model.toggleDone(todo) }
            }
            .padding(.leading, -12)

            Button { if !SwipeGuard.justSwiped { onOpen() } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(todo.title.isEmpty ? "New to-do" : todo.title)
                            .font(.geist(18, emphasized ? .semibold : .regular, relativeTo: .title3))
                            .tracking(-0.27)
                            .foregroundStyle(todo.isDone ? Color.bxMuted : Color.bxInk)
                            .strikethrough(todo.isDone, color: .bxMuted)
                            .multilineTextAlignment(.leading)
                        if todo.remindAt != nil && !todo.isDone {
                            Image(systemName: "bell")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.bxMuted)
                                .accessibilityLabel("Reminder set")
                        }
                    }
                    TodoMetaLine(todo: todo)
                }
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the to-do")

            if !todo.isDone {
                AssigneeAvatarMenu(todo: todo, size: 26)
                    .padding(.top, 2)
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 10)
        .opacity(todo.isDone ? 0.75 : 1)
    }
}

/// The open, editable to-do card (Things-style): title, notes, date pill, assignee pill.
struct TodoCard: View {
    @Environment(AppModel.self) private var model
    @Binding var todo: Todo
    var inChat = false
    let onPickDate: () -> Void
    var onClose: (() -> Void)? = nil

    @State private var showsAssignMenu = false
    @FocusState private var focus: Field?
    enum Field { case title, notes }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                CheckRing(isDone: todo.isDone, title: todo.title) {
                    var updated = todo
                    updated.doneAt = todo.isDone ? nil : .now
                    updated.doneBy = todo.isDone ? nil : model.userID
                    todo = updated
                }
                .padding(.leading, -10)
                TextField("New to-do", text: $todo.title, axis: .vertical)
                    .font(.geist(inChat ? 16 : 20, inChat ? .regular : .medium, relativeTo: inChat ? .body : .title3))
                    .tracking(inChat ? 0 : -0.3)
                    .foregroundStyle(Color.bxInk)
                    .focused($focus, equals: .title)
                    .submitLabel(.done)
                    .onSubmit { onClose?() }
                    // A wrapping field turns Return into a line break: treat it as Done instead.
                    .onChange(of: todo.title) { _, title in
                        guard title.contains(where: \.isNewline) else { return }
                        todo.title = title.filter { !$0.isNewline }
                        onClose?()
                    }
                    .frame(minHeight: Spacing.tapTarget)
                if inChat, let list = model.list(todo.listID) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(list.swatch).frame(width: 12, height: 12)
                        Text(list.name).font(.geistMono(12, relativeTo: .caption)).foregroundStyle(Color.bxMuted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("In \(list.name)")
                }
            }

            if !inChat {
                TextField("Add notes", text: $todo.notes, axis: .vertical)
                    .font(.geist(15, relativeTo: .subheadline))
                    .lineSpacing(4)
                    .foregroundStyle(Color.bxInk72)
                    .focused($focus, equals: .notes)
                    .lineLimit(1...6)
                    .padding(.leading, 34)
                    .accessibilityLabel("Notes")
            }

            FlowRow {
                DeepPill(minHeight: inChat ? 30 : 34, action: onPickDate) {
                    HStack(spacing: 7) {
                        Image(systemName: "calendar").font(.system(size: 13)).accessibilityHidden(true)
                        Text(dateLabel)
                        if let remind = todo.remindAt {
                            HStack(spacing: 4) {
                                Text("·")
                                Image(systemName: "bell").font(.system(size: 12))
                                Text(DateText.time(remind))
                            }
                            .foregroundStyle(Color.bxMuted)
                        }
                    }
                    .font(.geist(inChat ? 13 : 14, relativeTo: .subheadline))
                }
                .accessibilityLabel("When: \(dateLabel)\(todo.remindAt.map { ", reminder at \(DateText.time($0))" } ?? "")")
                .accessibilityHint("Change the date or reminder")

                Button {
                    withAnimation(Motion.fill) { showsAssignMenu.toggle() }
                } label: {
                    Group {
                        if let assignee = model.person(todo.assigneeID) {
                            PersonAvatar(person: assignee, size: inChat ? 22 : 26)
                        } else {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.bxMuted)
                        }
                    }
                    .frame(width: inChat ? 30 : 34, height: inChat ? 30 : 34)
                    .background(showsAssignMenu ? Color.bxHover : Color.bxDeep, in: Circle())
                    .frame(width: inChat ? 34 : Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.person(todo.assigneeID).map { "Assigned to \($0.displayName). Change" } ?? "Assign")

                if inChat {
                    ForEach(todo.aboutIDs.compactMap { model.person($0) }) { person in
                        HStack(spacing: 6) {
                            PersonAvatar(person: person, size: 18)
                            Text("For \(person.displayName)")
                        }
                        .font(.geist(13, relativeTo: .footnote))
                        .foregroundStyle(Color.bxInk)
                        .padding(.leading, 8).padding(.trailing, 10)
                        .frame(minHeight: 30)
                        .background(Color.bxDeep, in: Capsule())
                        .frame(minHeight: Spacing.tapTarget)
                    }
                }
            }
            .padding(.leading, inChat ? 0 : 28)

            if showsAssignMenu {
                AssignMenu(selected: todo.assigneeID) { personID in
                    todo.assigneeID = personID
                    withAnimation(Motion.fill) { showsAssignMenu = false }
                }
                .padding(.leading, 28)
                .transition(.opacity)
            }
        }
        .padding(.top, inChat ? 8 : 10)
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.bottom, inChat ? 12 : 14)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: inChat ? 16 : Radius.card, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: inChat ? 16 : Radius.card, style: .continuous))
        .shadow(color: .bxCardShadow, radius: inChat ? 12 : 16, y: inChat ? 8 : 12)
        .onAppear { if todo.title.isEmpty { focus = .title } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(inChat ? "New to-do" : "To-do")
    }

    private var dateLabel: String {
        todo.due.map { DateText.relativeDay($0) } ?? "Add date"
    }
}

/// Inline "Assign to" menu: parents, then "Remove person".
/// The person avatar on a to-do row. Tapping it picks who the to-do is assigned to.
struct AssigneeAvatarMenu: View {
    @Environment(AppModel.self) private var model
    let todo: Todo
    var size: CGFloat = 26
    var ring: Color? = nil

    var body: some View {
        let assignee = model.person(todo.assigneeID)
        Menu {
            Section("Assign to") {
                ForEach(model.people) { person in
                    Button { assign(person.id) } label: {
                        if person.id == todo.assigneeID {
                            Label(person.displayName, systemImage: "checkmark")
                        } else {
                            Text(person.displayName)
                        }
                    }
                }
            }
            if todo.assigneeID != nil {
                Button(role: .destructive) { assign(nil) } label: { Label("Not assigned", systemImage: "person.slash") }
            }
        } label: {
            Group {
                if let assignee {
                    PersonAvatar(person: assignee, size: size, ring: ring)
                } else {
                    EmptyAvatar(size: size)
                }
            }
            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .padding(.trailing, -(Spacing.tapTarget - size) / 2)
        .accessibilityLabel(assignee.map { "Assigned to \($0.displayName)" } ?? "Not assigned")
        .accessibilityHint("Changes who this is assigned to")
    }

    private func assign(_ id: UUID?) {
        guard id != todo.assigneeID else { return }
        var updated = todo
        updated.assigneeID = id
        model.save(updated)
    }
}

struct AssignMenu: View {
    @Environment(AppModel.self) private var model
    let selected: UUID?
    let onPick: (UUID?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.people) { person in
                Button { onPick(person.id) } label: {
                    HStack(spacing: 10) {
                        PersonAvatar(person: person, size: 22)
                        Text(person.displayName).frame(maxWidth: .infinity, alignment: .leading)
                        if person.id == selected {
                            Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxInk)
                    .padding(.horizontal, 10)
                    .frame(minHeight: Spacing.tapTarget)
                    .background(person.id == selected ? Color.bxHover : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(person.id == selected ? .isSelected : [])
            }
            if selected != nil {
                Rectangle().fill(Color.bxLine).frame(height: 1).padding(.horizontal, 6).padding(.vertical, 4)
                Button { onPick(nil) } label: {
                    Text("Remove person")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxDueOverdue)
                        .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, alignment: .leading)
                        .padding(.horizontal, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(Color.bxBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.bxLine, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assign to")
    }
}

/// Wraps pills onto new lines when they don't fit (large Dynamic Type).
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
