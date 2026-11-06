import SwiftUI

/// Quick add from Today's +: title, list, date (Today by default) and person, then Add.
struct NewTodoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Todo
    @State private var showsWhen = false
    @FocusState private var titleFocused: Bool

    private let showsTitle: Bool

    init(draft: Todo, showsTitle: Bool = true) {
        _draft = State(initialValue: draft)
        self.showsTitle = showsTitle
    }

    private var canAdd: Bool {
        !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showsTitle {
            HStack {
                if showsTitle {
                    Text("New to-do")
                        .font(.geist(17, .medium, relativeTo: .headline))
                        .foregroundStyle(Color.bxInk)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .font(.geist(16, relativeTo: .body))
                    .foregroundStyle(Color.bxMuted)
                    .frame(minHeight: Spacing.tapTarget)
            }
            }

            TextField("What needs doing?", text: $draft.title, axis: .vertical)
                .font(.geist(20, .medium, relativeTo: .title3))
                .foregroundStyle(Color.bxInk)
                .tint(.bxAccent)
                .lineLimit(1...4)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit(add)
                // Return in a wrapping field adds a line break: treat it as Add.
                .onChange(of: draft.title) { _, title in
                    guard title.contains(where: \.isNewline) else { return }
                    draft.title = title.filter { !$0.isNewline }
                    add()
                }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    listMenu
                    DeepPill(action: { titleFocused = false; showsWhen = true }) {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar").font(.system(size: 13))
                            Text(dateLabel)
                        }
                    }
                    .accessibilityLabel("Date, \(dateLabel)")
                    personMenu
                }
            }
            .scrollIndicators(.hidden)

            Button(action: add) {
                Text("Add to-do")
                    .font(.geist(17, .medium, relativeTo: .body))
                    .foregroundStyle(Color.bxOnAccent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.bxAccent.opacity(canAdd ? 1 : 0.45), in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .disabled(!canAdd)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .background(Color.bxBg)
        .onAppear { titleFocused = true }
        .sheet(isPresented: $showsWhen) {
            WhenSheet(todo: $draft, onClose: { showsWhen = false })
                .padding(.horizontal, 12)
                .presentationDetents([.large])
                .presentationBackground(Color.bxSheetScrim)
        }
    }

    // MARK: Pieces

    private var dateLabel: String {
        guard let due = draft.due else { return "No date" }
        var text = DateText.relativeDay(due)
        if let remind = draft.remindAt { text += " · \(DateText.time(remind))" }
        return text
    }

    private var listMenu: some View {
        let current = model.list(draft.listID)
        return Menu {
            ForEach(model.lists) { list in
                Button {
                    draft.listID = list.id
                    draft.householdID = list.householdID
                } label: {
                    if list.id == draft.listID { Label(list.name, systemImage: "checkmark") } else { Text(list.name) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let current {
                    ListIcon(color: current.swatch, shape: current.glyph, size: 14)
                }
                Text(current?.name ?? "List")
            }
            .font(.geist(14, relativeTo: .subheadline))
            .foregroundStyle(Color.bxInk)
            .padding(.leading, 10).padding(.trailing, 12)
            .frame(minHeight: 34)
            .background(Color.bxDeep, in: Capsule())
            .frame(minHeight: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("List, \(current?.name ?? "none")")
    }

    private var personMenu: some View {
        let assignee = model.person(draft.assigneeID)
        return Menu {
            Section("Assign to") {
                ForEach(model.people) { person in
                    Button { draft.assigneeID = person.id } label: {
                        if person.id == draft.assigneeID {
                            Label(person.displayName, systemImage: "checkmark")
                        } else {
                            Text(person.displayName)
                        }
                    }
                }
            }
            if draft.assigneeID != nil {
                Button("Not assigned") { draft.assigneeID = nil }
            }
        } label: {
            HStack(spacing: 6) {
                if let assignee {
                    PersonAvatar(person: assignee, size: 20)
                    Text(assignee.displayName)
                } else {
                    Image(systemName: "person").font(.system(size: 13))
                    Text("Person")
                }
            }
            .font(.geist(14, relativeTo: .subheadline))
            .foregroundStyle(Color.bxInk)
            .padding(.leading, 9).padding(.trailing, 12)
            .frame(minHeight: 34)
            .background(Color.bxDeep, in: Capsule())
            .frame(minHeight: Spacing.tapTarget)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(assignee.map { "Assigned to \($0.displayName)" } ?? "Not assigned")
    }

    private func add() {
        guard canAdd, model.list(draft.listID) != nil else { return }
        var todo = draft
        todo.title = todo.title.trimmingCharacters(in: .whitespacesAndNewlines)
        todo.createdAt = .now
        model.save(todo)
        dismiss()
    }
}
