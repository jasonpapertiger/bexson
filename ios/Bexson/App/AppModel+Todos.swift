import Foundation
import Supabase

/// To-dos and lists. Changes apply locally first, then save.
extension AppModel {
    func todo(_ id: UUID) -> Todo? {
        todos.first { $0.id == id }
    }

    /// Replaces a to-do locally and saves the whole row.
    func save(_ todo: Todo) {
        if let index = todos.firstIndex(where: { $0.id == todo.id }) {
            todos[index] = todo
        } else {
            todos.append(todo)
        }
        persist(todo)
    }

    /// Adds a blank draft (not saved until it has a title).
    func insertDraft(_ todo: Todo) {
        guard self.todo(todo.id) == nil else { return }
        todos.append(todo)
    }

    /// Live edit (typing): updates now, saves after a short pause. Only updates a to-do that
    /// still exists, so a text field's last write after its card closed can't bring it back.
    func edit(_ todo: Todo) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        guard todos[index] != todo else { return }
        todos[index] = todo
        pendingSaves[todo.id]?.cancel()
        pendingSaves[todo.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.persist(todo)
        }
    }

    /// Saves a card that just closed, after its text field has delivered its last edit
    /// (a focused field can hand over its final text only as it resigns).
    func commitAfterClose(_ id: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            commit(id)
        }
    }

    /// Saves any pending edit now (when a card closes).
    func commit(_ id: UUID) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = nil
        guard var todo = todo(id) else { return }
        let trimmed = todo.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != todo.title, !trimmed.isEmpty {
            todo.title = trimmed
            if let index = todos.firstIndex(where: { $0.id == id }) { todos[index] = todo }
        }
        if trimmed.isEmpty {
            // A cleared title deletes the to-do, on the server too if it was ever saved.
            if persistedTodoIDs.contains(id) { delete(todo) } else { todos.removeAll { $0.id == id } }
        } else {
            persist(todo)
        }
    }

    func toggleDone(_ todo: Todo) {
        var updated = todo
        updated.doneAt = todo.isDone ? nil : .now
        updated.doneBy = todo.isDone ? nil : userID
        save(updated)
    }

    /// A blank to-do at the top of a list (saved once it has a title).
    func makeDraft(in listID: UUID, id: UUID = UUID()) -> Todo {
        let householdID = list(listID)?.householdID ?? householdID ?? UUID()
        let topSort = (todos.filter { $0.listID == listID }.map(\.sort).min() ?? 0) - 1
        return Todo(
            id: id, listID: listID, householdID: householdID, title: "", notes: "",
            dueDate: nil, remindAt: nil, assigneeID: nil, aboutIDs: [], doneAt: nil,
            doneBy: nil, sort: topSort, createdAt: .now
        )
    }

    func duplicate(_ todo: Todo) -> Todo {
        var copy = todo
        copy.id = UUID()
        copy.doneAt = nil
        copy.doneBy = nil
        copy.sort = todo.sort + 1
        copy.createdAt = .now
        save(copy)
        return copy
    }

    func move(_ todo: Todo, to listID: UUID) {
        var moved = todo
        moved.listID = listID
        save(moved)
    }

    func delete(_ todo: Todo) {
        pendingSaves[todo.id]?.cancel()
        pendingSaves[todo.id] = nil
        todos.removeAll { $0.id == todo.id }
        guard let client else { return }
        let previous = saveChains[todo.id]
        saveChains[todo.id] = Task {
            await previous?.value
            do {
                try await client.from("todos").delete().eq("id", value: todo.id).execute()
                persistedTodoIDs.remove(todo.id)
            } catch {
                report(error, "Couldn't delete that to-do.")
                todos.append(todo)
            }
        }
    }

    /// Saves the whole row. Saves for one to-do run one after another, so an older
    /// state can never land after a newer one.
    private func persist(_ todo: Todo) {
        pendingSaves[todo.id]?.cancel()
        pendingSaves[todo.id] = nil
        guard let client, !todo.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let previous = saveChains[todo.id]
        saveChains[todo.id] = Task {
            await previous?.value
            do {
                try await client.from("todos").upsert(TodoWrite(todo)).execute()
                persistedTodoIDs.insert(todo.id)
            } catch {
                report(error, "Couldn't save that to-do. Check your connection.")
            }
        }
    }

    // MARK: - Lists

    @discardableResult
    func createList(name: String, color: ListColor, shared: Bool) async -> TodoList? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let shapes = ListShape.allCases
        let shape = shapes[lists.count % shapes.count]
        let sort = (lists.map(\.sort).max() ?? 0) + 1
        guard let client, let householdID else {
            let list = TodoList(id: UUID(), householdID: householdID ?? UUID(), name: trimmed, color: color.rawValue,
                                shape: shape.rawValue, visibility: shared ? "shared" : "private",
                                ownerID: userID ?? UUID(), sort: sort)
            lists.append(list)
            return list
        }
        do {
            let list: TodoList = try await client.from("todo_lists")
                .insert(NewTodoList(householdID: householdID, name: trimmed, color: color.rawValue,
                                    shape: shape.rawValue, visibility: shared ? "shared" : "private", sort: sort))
                .select()
                .single()
                .execute()
                .value
            lists.append(list)
            return list
        } catch {
            report(error, "Couldn't create that list.")
            return nil
        }
    }

    /// Renames a list (either parent can rename a list they can see).
    func renameList(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = lists.firstIndex(where: { $0.id == id }),
              lists[index].name != trimmed else { return }
        let previous = lists[index].name
        lists[index].name = trimmed
        guard let client else { return }
        Task {
            do {
                try await client.from("todo_lists").update(["name": trimmed]).eq("id", value: id).execute()
            } catch {
                if let i = lists.firstIndex(where: { $0.id == id }) { lists[i].name = previous }
                report(error, "Couldn't rename that list.")
            }
        }
    }

    /// Deletes a list and its to-dos (the database cascades).
    func deleteList(_ id: UUID) async -> Bool {
        let previousLists = lists, previousTodos = todos
        lists.removeAll { $0.id == id }
        todos.removeAll { $0.listID == id }
        guard let client else { return true }
        do {
            try await client.from("todo_lists").delete().eq("id", value: id).execute()
            return true
        } catch {
            lists = previousLists
            todos = previousTodos
            report(error, "Couldn't delete that list.")
            return false
        }
    }

    /// Changes a list's color.
    func recolorList(_ id: UUID, to color: ListColor) {
        guard let index = lists.firstIndex(where: { $0.id == id }), lists[index].color != color.rawValue else { return }
        let previous = lists[index].color
        lists[index].color = color.rawValue
        guard let client else { return }
        Task {
            do {
                try await client.from("todo_lists").update(["color": color.rawValue]).eq("id", value: id).execute()
            } catch {
                if let i = lists.firstIndex(where: { $0.id == id }) { lists[i].color = previous }
                report(error, "Couldn't change that list's color.")
            }
        }
    }

    /// The list new to-dos go into: the first list, or a shared "Family" list made on first use.
    func defaultList() async -> TodoList? {
        if let first = lists.first { return first }
        return await createList(name: "Family", color: .teal, shared: true)
    }
}
