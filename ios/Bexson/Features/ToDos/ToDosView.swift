import SwiftUI

/// One list: header, person filter, to-dos that open in place, When? dialog,
/// Move / Duplicate / Delete pill, show/hide completed.
struct ToDosView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let listID: UUID

    @State private var openID: UUID?
    /// Row order frozen while a card is open, so editing its date doesn't make it jump.
    @State private var frozenOrder: [UUID]?
    @State private var selection = BulkSelection()
    @State private var showsWhen = false
    @State private var filter: UUID?
    @State private var showsCompleted = false
    @State private var confirmsDelete = false
    @State private var confirmsDeleteList = false
    @State private var isRenaming = false
    @State private var showsColors = false
    @State private var nameDraft = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                TopBar(onBack: { router.back() }) {
                    HStack(spacing: 4) {
                        if list != nil {
                            Menu {
                                Button { startRename() } label: { Label("Rename", systemImage: "pencil") }
                                Button(role: .destructive) { confirmsDeleteList = true } label: {
                                    Label("Delete list", systemImage: "trash")
                                }
                            } label: {
                                MoreButtonLabel()
                            }
                            .accessibilityLabel("List options")
                        }
                        PlusButton(label: "New to-do", action: addTodo)
                    }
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

            if selection.isActive {
                BulkActionBar(selection: selection)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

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
        .onChange(of: openID) { old, newValue in
            router.isEditingTodo = newValue != nil
            if newValue == nil {
                withAnimation(Motion.sheet) { frozenOrder = nil }
            } else if old == nil {
                frozenOrder = nil
                frozenOrder = openTodos.map(\.id)
            }
        }
        .onChange(of: listID) { _, _ in close() }
        .animation(Motion.fill, value: selection.isActive)
        .onChange(of: selection.isActive) { _, active in router.isSelecting = active }
        .onAppear {
            if router.newTodoInList == listID {
                router.newTodoInList = nil
                addTodo()
            }
            openRequestedTodo()
        }
        .onChange(of: router.openTodoID) { _, _ in openRequestedTodo() }
        .onDisappear {
            selection.clear()
            router.isSelecting = false
            if let openID { model.commitAfterClose(openID) }
            router.isEditingTodo = false
        }
        .confirmationDialog("Delete \(list?.name ?? "this list")?", isPresented: $confirmsDeleteList, titleVisibility: .visible) {
            Button("Delete list", role: .destructive) { deleteList() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let count = model.todos.filter { $0.listID == listID }.count
            Text(count == 0 ? "This can't be undone." : "Its \(count == 1 ? "1 to-do" : "\(count) to-dos") will be deleted too. This can't be undone.")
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
                        Button {
                            close()
                            withAnimation(Motion.sheet) { showsColors.toggle() }
                        } label: {
                            ListIcon(color: list.swatch, shape: list.glyph, size: 24)
                                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, -10)
                        .accessibilityLabel("List color")
                        .accessibilityHint("Shows colors to choose from")
                        if isRenaming {
                            TextField("List name", text: $nameDraft)
                                .bxType(.greeting)
                                .foregroundStyle(Color.bxInk)
                                .tint(.bxAccent)
                                .focused($nameFocused)
                                .submitLabel(.done)
                                .onSubmit { finishRename() }
                                .onChange(of: nameFocused) { _, focused in if !focused { finishRename() } }
                        } else {
                            Text(list.name)
                                .bxType(.greeting)
                                .foregroundStyle(Color.bxInk)
                                .contentShape(Rectangle())
                                .onTapGesture { startRename() }
                                .accessibilityAddTraits([.isHeader, .isButton])
                                .accessibilityHint("Tap to rename")
                        }
                    }
                    if showsColors {
                        colorPicker(list)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    Text("\(model.sharingLine(for: list)) · \(model.openTodos(in: list.id).count) left")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, 14)
                .opacity(dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    endRename()
                    close()
                }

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
                .simultaneousGesture(TapGesture().onEnded { endRename() })
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Show to-dos for")

                VStack(alignment: .leading, spacing: 0) {
                    Hairline().padding(.top, 16).padding(.bottom, 8)

                    let open = openTodos
                    let urgent = urgentID(in: open)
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
                            SelectableRow(isSelecting: selection.isActive, isSelected: selection.todoIDs.contains(todo.id),
                                          toggle: { selectTodo(todo.id) }) {
                                TodoRow(todo: todo, emphasized: todo.id == urgent) { toggleOpen(todo.id) }
                            }
                            .opacity(dim)
                        }
                    }

                    completedSection
                }
                .padding(.horizontal, Spacing.page)
            }
            .padding(.bottom, 140)
            // Tapping any empty part of the page closes an open card.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        endRename()
                        if openID != nil { close() }
                    }
            }
            .frame(minHeight: 600, alignment: .top)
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
        // The card is still open: save a titled to-do, but never discard an untitled draft here.
        if let todo = model.todo(id), !todo.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.commit(id)
        }
    }

    // MARK: Data

    private var filtered: [Todo] {
        model.todos.filter { todo in
            todo.listID == listID && (filter.map { todo.assigneeID == $0 || todo.aboutIDs.contains($0) } ?? true)
        }
    }

    private var openTodos: [Todo] {
        let candidates = filtered.filter { !$0.isDone || $0.id == openID }
        if let frozenOrder {
            let rank = Dictionary(uniqueKeysWithValues: frozenOrder.enumerated().map { ($1, $0) })
            return candidates.sorted { (rank[$0.id] ?? -1) < (rank[$1.id] ?? -1) }
        }
        let sorted = candidates.sortedByUrgency()
        // Keep a freshly created draft at the top.
        return sorted.filter { $0.title.isEmpty } + sorted.filter { !$0.title.isEmpty }
    }

    private var completedTodos: [Todo] {
        filtered.filter { $0.isDone && $0.id != openID }
            .sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }

    /// The single most urgent to-do gets 600 weight: the oldest overdue, else the first due today.
    /// Computed once per render from the already-sorted open list (it used to re-filter and re-sort per row).
    private func urgentID(in sorted: [Todo]) -> UUID? {
        let open = sorted.filter { !$0.isDone }
        return open.first { DateText.dueState($0.due) == .overdue }?.id
            ?? open.first { DateText.dueState($0.due) == .today }?.id
    }

    private func binding(for id: UUID) -> Binding<Todo> {
        Binding {
            // Never mint a new to-do in a getter: fall back to a blank with the same id.
            model.todo(id) ?? model.makeDraft(in: listID, id: id)
        } set: { model.edit($0) }
    }

    private func toggleOpen(_ id: UUID) {
        endRename()
        if let openID { model.commitAfterClose(openID) }
        openID = openID == id ? nil : id
    }

    private func close() {
        if let openID { model.commitAfterClose(openID) }
        openID = nil
        showsWhen = false
    }

    private func colorPicker(_ list: TodoList) -> some View {
        HStack(spacing: 4) {
            ForEach(ListColor.allCases) { color in
                let isSelected = list.color.caseInsensitiveCompare(color.rawValue) == .orderedSame
                Button {
                    model.recolorList(list.id, to: color)
                    withAnimation(Motion.sheet) { showsColors = false }
                } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(color.color)
                        .frame(width: 26, height: 26)
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Color.bxInk, lineWidth: 1.5)
                                    .frame(width: 34, height: 34)
                            }
                        }
                        .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .background(Color.bxSurface, in: Capsule())
        .bxPill(Capsule())
        .padding(.vertical, 4)
    }

    /// Selecting closes an open card first (Things-style).
    private func selectTodo(_ id: UUID) {
        if openID != nil { close() }
        selection.toggleTodo(id)
    }

    /// Opens the to-do Today asked for (if it's in this list).
    private func openRequestedTodo() {
        guard let id = router.openTodoID, model.todo(id)?.listID == listID else { return }
        router.openTodoID = nil
        if let openID, openID != id { model.commitAfterClose(openID) }
        openID = id
    }

    /// Ends title editing (hides the cursor) when the user taps anywhere else.
    private func endRename() {
        if isRenaming { nameFocused = false }
    }

    private func startRename() {
        guard let list else { return }
        close()
        nameDraft = list.name
        isRenaming = true
        nameFocused = true
    }

    private func finishRename() {
        guard isRenaming else { return }
        isRenaming = false
        model.renameList(listID, to: nameDraft)
    }

    private func deleteList() {
        let id = listID
        Task {
            if await model.deleteList(id) { router.back() }
        }
    }

    private func addTodo() {
        if let openID { model.commitAfterClose(openID) }
        let draft = model.makeDraft(in: listID)
        model.insertDraft(draft)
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
