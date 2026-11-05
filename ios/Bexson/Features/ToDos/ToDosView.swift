import SwiftUI

/// One list: header, person filter, to-dos that open in place, When? dialog,
/// Move / Duplicate / Delete pill, show/hide completed.
struct ToDosView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let listID: UUID

    @State private var openID: UUID?
    @State private var showsWhen = false
    @State private var filter: UUID?
    @State private var showsCompleted = false
    @State private var confirmsDelete = false

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                TopBar(onSidebar: { router.isSidebarOpen = true }) {
                    PlusButton(label: "New to-do", action: addTodo)
                }
                if let list {
                    content(list)
                } else {
                    ContentUnavailableView("List not found", systemImage: "checklist")
                        .foregroundStyle(Color.bxMuted)
                    Spacer()
                }
            }

            BottomFade(height: 120).ignoresSafeArea(edges: .bottom)

            if openID != nil && !showsWhen {
                actionPill
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }

            if showsWhen, let openID, model.todo(openID) != nil {
                whenLayer(openID)
            }
        }
        .animation(Motion.sheet(reduceMotion: reduceMotion), value: showsWhen)
        .animation(Motion.dim, value: openID)
        .onChange(of: openID) { _, newValue in router.isEditingTodo = newValue != nil }
        .onChange(of: listID) { _, _ in close() }
        .onDisappear {
            if let openID { model.commit(openID) }
            router.isEditingTodo = false
        }
        .confirmationDialog("Delete this to-do?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let openID, let todo = model.todo(openID) {
                    close()
                    model.delete(todo)
                }
            }
        }
    }

    private var list: TodoList? { model.list(listID) }
    private var dim: Double { openID == nil ? 1 : 0.35 }

    // MARK: Content

    private func content(_ list: TodoList) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        ListIcon(color: list.swatch, shape: list.glyph, size: 24)
                        Text(list.name)
                            .bxType(.greeting)
                            .foregroundStyle(Color.bxInk)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("\(model.sharingLine(for: list)) · \(model.openTodos(in: list.id).count) left")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, 14)
                .opacity(dim)
                .onTapGesture { close() }

                ScrollView(.horizontal) {
                    HStack(spacing: 2) {
                        FilterPill(title: "Everyone", isSelected: filter == nil) { filter = nil }
                        ForEach(model.people) { person in
                            FilterPill(title: person.displayName, person: person, isSelected: filter == person.id) {
                                filter = filter == person.id ? nil : person.id
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .padding(.top, 10)
                .padding(.bottom, 4)
                .opacity(dim)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Show to-dos for")

                VStack(alignment: .leading, spacing: 0) {
                    Hairline().padding(.top, 16).padding(.bottom, 8)

                    let open = openTodos
                    if open.isEmpty {
                        Text(filter == nil ? "Nothing left. Tap + to add a to-do." : "Nothing for this person.")
                            .font(.geist(15, relativeTo: .subheadline))
                            .foregroundStyle(Color.bxMuted)
                            .padding(.vertical, 12)
                    }
                    ForEach(open) { todo in
                        if todo.id == openID {
                            TodoCard(todo: binding(for: todo.id), onPickDate: { showsWhen = true }, onClose: close)
                                .padding(.horizontal, -12)
                                .padding(.top, 4)
                                .padding(.bottom, 10)
                                .transition(.opacity)
                        } else {
                            TodoRow(todo: todo, emphasized: todo.id == urgentID) { toggleOpen(todo.id) }
                                .opacity(dim)
                        }
                    }

                    completedSection
                }
                .padding(.horizontal, Spacing.page)
            }
            .padding(.bottom, 140)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await model.loadAll() }
    }

    @ViewBuilder
    private var completedSection: some View {
        let done = completedTodos
        if !done.isEmpty {
            Button {
                withAnimation(Motion.sheet(reduceMotion: reduceMotion)) { showsCompleted.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(showsCompleted ? 90 : 0))
                    Text("\(showsCompleted ? "Hide" : "Show") completed · \(done.count)")
                        .font(.geist(15, relativeTo: .subheadline))
                }
                .foregroundStyle(Color.bxMuted)
                .padding(.horizontal, 10)
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -10)
            .padding(.top, 4)
            .opacity(dim)
            .accessibilityAddTraits(showsCompleted ? .isSelected : [])

            if showsCompleted {
                ForEach(done) { todo in
                    TodoRow(todo: todo) { toggleOpen(todo.id) }
                        .opacity(dim)
                }
            }
        }
    }

    // MARK: Floating action pill

    private var actionPill: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(model.lists.filter { $0.id != listID }) { other in
                    Button(other.name) {
                        if let openID, let todo = model.todo(openID) {
                            close()
                            model.move(todo, to: other.id)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .medium))
                    Text("Move").font(.geist(15, .medium, relativeTo: .subheadline))
                }
                .foregroundStyle(Color.bxInk)
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .frame(minHeight: Spacing.tapTarget)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Move to another list")

            Rectangle().fill(Color.bxLine).frame(width: 1, height: 22).accessibilityHidden(true)

            Button {
                if let openID, let todo = model.todo(openID) {
                    model.commit(openID)
                    let copy = model.duplicate(todo)
                    self.openID = copy.id
                }
            } label: {
                Image(systemName: "plus.square.on.square")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.bxInk)
                    .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Duplicate")

            Button { confirmsDelete = true } label: {
                Image(systemName: "trash")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.bxDueOverdue)
                    .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete")
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .background(Color.bxSurface, in: Capsule())
        .bxPill(Capsule())
        .shadow(color: .bxFloatShadow.opacity(0.9), radius: 15, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("To-do actions")
    }

    // MARK: When? layer

    private func whenLayer(_ id: UUID) -> some View {
        ZStack(alignment: .top) {
            Color.bxSheetScrim
                .ignoresSafeArea()
                .onTapGesture { closeWhen(id) }
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)
            WhenSheet(todo: binding(for: id), onClose: { closeWhen(id) })
                .padding(.horizontal, Spacing.page)
                .padding(.top, 66)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
        }
    }

    private func closeWhen(_ id: UUID) {
        showsWhen = false
        model.commit(id)
    }

    // MARK: Data

    private var filtered: [Todo] {
        model.todos.filter { todo in
            todo.listID == listID && (filter.map { todo.assigneeID == $0 || todo.aboutIDs.contains($0) } ?? true)
        }
    }

    private var openTodos: [Todo] {
        filtered.filter { !$0.isDone || $0.id == openID }
            .sorted { lhs, rhs in
                // Keep a freshly created draft at the top.
                if lhs.title.isEmpty != rhs.title.isEmpty { return lhs.title.isEmpty }
                return lhs.urgencyKey < rhs.urgencyKey
            }
    }

    private var completedTodos: [Todo] {
        filtered.filter { $0.isDone && $0.id != openID }
            .sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }

    /// The single most urgent to-do gets 600 weight: the oldest overdue, else the first due today.
    private var urgentID: UUID? {
        let open = filtered.filter { !$0.isDone }.sorted { $0.urgencyKey < $1.urgencyKey }
        return open.first { DateText.dueState($0.due) == .overdue }?.id
            ?? open.first { DateText.dueState($0.due) == .today }?.id
    }

    private func binding(for id: UUID) -> Binding<Todo> {
        Binding {
            model.todo(id) ?? model.makeDraft(in: listID)
        } set: { model.edit($0) }
    }

    private func toggleOpen(_ id: UUID) {
        if let openID { model.commit(openID) }
        openID = openID == id ? nil : id
    }

    private func close() {
        if let openID { model.commit(openID) }
        openID = nil
        showsWhen = false
    }

    private func addTodo() {
        if let openID { model.commit(openID) }
        let draft = model.makeDraft(in: listID)
        model.edit(draft)
        openID = draft.id
    }
}

#Preview("To-Dos · Light") {
    PreviewHost { ToDosView(listID: SampleData.familyList.id) }
}

#Preview("To-Dos · Dark") {
    PreviewHost(scheme: .dark) { ToDosView(listID: SampleData.familyList.id) }
}

#Preview("To-Dos, open · Light") {
    @Previewable @State var todo = SampleData.todos[3]
    PreviewHost {
        TodoCard(todo: $todo, onPickDate: {}).padding(12)
    }
}

#Preview("To-Dos, open · Dark") {
    @Previewable @State var todo = SampleData.todos[3]
    PreviewHost(scheme: .dark) {
        TodoCard(todo: $todo, onPickDate: {}).padding(12)
    }
}
