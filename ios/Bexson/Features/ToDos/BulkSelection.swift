import SwiftUI

/// Things-style multi-select: swipe a row left to select it; while anything is selected, tapping rows
/// adds or removes them and a floating bar acts on all of them (When, Move, Delete, •••).
@Observable
@MainActor
final class BulkSelection {
    var todoIDs: Set<UUID> = []
    var eventIDs: Set<UUID> = []

    var isActive: Bool { !todoIDs.isEmpty || !eventIDs.isEmpty }
    var count: Int { todoIDs.count + eventIDs.count }

    func toggleTodo(_ id: UUID) {
        if todoIDs.contains(id) { todoIDs.remove(id) } else { todoIDs.insert(id) }
    }

    func toggleEvent(_ id: UUID) {
        if eventIDs.contains(id) { eventIDs.remove(id) } else { eventIDs.insert(id) }
    }

    func clear() {
        todoIDs = []
        eventIDs = []
    }
}

// MARK: - Swipe guard

/// A horizontal swipe on a row ends with a touch-up that buttons inside the row also see as a tap.
/// Rows check this before opening, so a swipe never also opens what was swiped.
@MainActor
enum SwipeGuard {
    static var lastSwipe: Date = .distantPast
    static var justSwiped: Bool { Date.now.timeIntervalSince(lastSwipe) < 0.45 }
}

// MARK: - Row wrapper

/// Adds swipe-left-to-select, a highlight, and a selection circle to any row.
struct SelectableRow<Content: View>: View {
    let isSelecting: Bool
    let isSelected: Bool
    let toggle: () -> Void
    @ViewBuilder var content: Content

    @GestureState private var dragX: CGFloat = 0
    /// Blocks the row's own tap for a moment after a swipe, so a swipe never also opens it.
    @State private var swipedRecently = false

    var body: some View {
        content
            .allowsHitTesting(dragX == 0 && !swipedRecently)
            .padding(.trailing, isSelecting ? 40 : 0)
            // While selecting, a tap anywhere on the row selects or deselects it.
            .overlay {
                if isSelecting {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(Motion.fill) { toggle() } }
                }
            }
            .overlay(alignment: .trailing) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(isSelected ? Color.bxAccent : Color.bxMuted.opacity(0.6))
                        .frame(width: 32)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                        .accessibilityHidden(true)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.bxAccentTint : .clear)
                    .padding(.horizontal, -10)
            }
            .offset(x: dragX)
            .simultaneousGesture(
                DragGesture(minimumDistance: 18)
                    .updating($dragX) { value, state, _ in
                        let dx = value.translation.width
                        guard dx < 0, abs(dx) > abs(value.translation.height) else { return }
                        state = max(dx, -70) * 0.6
                        if dx < -8 { SwipeGuard.lastSwipe = .now }
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        guard dx < -55, abs(dx) > abs(value.translation.height) else { return }
                        SwipeGuard.lastSwipe = .now
                        swipedRecently = true
                        withAnimation(Motion.fill) { if !isSelected { toggle() } }
                        Task {
                            try? await Task.sleep(for: .milliseconds(350))
                            swipedRecently = false
                        }
                    }
            )
            .accessibilityAction(named: isSelected ? "Deselect" : "Select") { toggle() }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Bulk bar

/// The floating bar while items are selected. Acts on every selected to-do and event.
struct BulkActionBar: View {
    @Environment(AppModel.self) private var model
    let selection: BulkSelection

    @State private var picksDate = false
    @State private var confirmsDelete = false
    @State private var pickedDate = Date.now

    private var todos: [Todo] { selection.todoIDs.compactMap { model.todo($0) } }
    private var events: [CalendarEvent] {
        selection.eventIDs.compactMap { CalendarStore.shared.event($0) }
            .filter { CalendarStore.shared.calendar($0.calendarID)?.isReadOnly == false }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button { withAnimation(Motion.fill) { selection.clear() } } label: {
                Text("\(selection.count)")
                    .font(.geist(15, .semibold, relativeTo: .subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Color.bxOnAccent)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Color.bxAccent, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.bxInk72, Color.bxSurface)
                            .offset(x: 6, y: -6)
                    }
                    .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(selection.count) selected. Clear selection")

            Menu {
                Button("Today") { reschedule(to: .now) }
                Button("Tomorrow") { reschedule(to: Calendar.current.date(byAdding: .day, value: 1, to: .now)) }
                Button("Next week") { reschedule(to: Calendar.current.date(byAdding: .day, value: 7, to: .now)) }
                Button("Pick a date…") { picksDate = true }
                if !todos.isEmpty {
                    Divider()
                    Button("No date") { reschedule(to: nil) }
                }
            } label: {
                BarLabel(icon: "calendar", title: "When")
            }

            Menu {
                ForEach(model.lists) { list in
                    Button(list.name) {
                        for todo in todos where todo.listID != list.id { model.move(todo, to: list.id) }
                        done()
                    }
                }
            } label: {
                BarLabel(icon: "arrow.right", title: "Move")
            }
            .disabled(todos.isEmpty)
            .opacity(todos.isEmpty ? 0.4 : 1)

            Button { confirmsDelete = true } label: {
                BarLabel(icon: "trash", title: "Delete", tint: .bxDueOverdue)
            }
            .buttonStyle(.plain)

            Menu {
                if !todos.isEmpty {
                    Button { complete() } label: { Label("Mark done", systemImage: "checkmark.circle") }
                    Menu("Assign to") {
                        ForEach(model.people) { person in
                            Button(person.displayName) { assign(person.id) }
                        }
                        Button("Not assigned") { assign(nil) }
                    }
                }
                if !events.isEmpty {
                    Menu("Calendar") {
                        ForEach(CalendarStore.shared.writableCalendars) { cal in
                            Button(cal.name) {
                                for var event in events { event.calendarID = cal.id; CalendarStore.shared.save(event) }
                                done()
                            }
                        }
                    }
                }
                Divider()
                Button("Cancel") { done() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.bxInk)
                    .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More actions")
        }
        .padding(.horizontal, 6)
        .frame(height: 56)
        .background(Color.bxSurface, in: Capsule())
        .bxPill(Capsule())
        .shadow(color: .bxFloatShadow.opacity(0.9), radius: 15, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for selected items")
        .confirmationDialog(deleteTitle, isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let locked = selection.eventIDs.count - events.count
            if locked > 0 { Text("\(locked) read-only event\(locked == 1 ? "" : "s") will be left as is.") }
        }
        .sheet(isPresented: $picksDate) {
            VStack(spacing: 12) {
                DatePicker("Date", selection: $pickedDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(.bxAccent)
                Button {
                    picksDate = false
                    reschedule(to: pickedDate)
                } label: {
                    Text("Move \(selection.count == 1 ? "it" : "them") here")
                        .font(.geist(17, .medium, relativeTo: .body))
                        .foregroundStyle(Color.bxOnAccent)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.bxAccent, in: Capsule())
                }
                .buttonStyle(PressableStyle())
            }
            .padding(20)
            .presentationDetents([.medium])
            .presentationBackground(Color.bxBg)
        }
    }

    private var deleteTitle: String {
        let n = todos.count + events.count
        return n == 1 ? "Delete 1 item?" : "Delete \(n) items?"
    }

    // MARK: Actions

    /// To-dos get the new date; events move to that day and keep their time.
    private func reschedule(to date: Date?) {
        let calendar = Calendar.current
        for var todo in todos {
            todo.dueDate = date.map { DayString.string(from: $0) }
            if date == nil { todo.remindAt = nil }
            if let date, let remind = todo.remindAt {
                let time = calendar.dateComponents([.hour, .minute], from: remind)
                todo.remindAt = calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: date)
            }
            model.save(todo)
        }
        if let date {
            let target = calendar.startOfDay(for: date)
            for var event in events {
                let shift = target.timeIntervalSince(calendar.startOfDay(for: event.start))
                event.start = event.start.addingTimeInterval(shift)
                event.end = event.end.addingTimeInterval(shift)
                CalendarStore.shared.save(event)
            }
        }
        done()
    }

    private func complete() {
        for todo in todos where !todo.isDone { model.toggleDone(todo) }
        done()
    }

    private func assign(_ id: UUID?) {
        for var todo in todos { todo.assigneeID = id; model.save(todo) }
        done()
    }

    private func deleteAll() {
        for todo in todos { model.delete(todo) }
        for event in events { CalendarStore.shared.delete(event.id) }
        done()
    }

    private func done() {
        withAnimation(Motion.fill) { selection.clear() }
    }
}

private struct BarLabel: View {
    let icon: String
    let title: String
    var tint: Color = .bxInk

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
            Text(title).font(.geist(15, .medium, relativeTo: .subheadline))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .frame(minHeight: Spacing.tapTarget)
        .contentShape(Rectangle())
    }
}

// MARK: - Add sheet (Upcoming +)

/// One sheet for adding either a to-do or an event, with a toggle at the top (To-do first).
struct AddItemSheet: View {
    enum Kind: Hashable { case todo, event }
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Kind = .todo
    let todoDraft: Todo
    let eventDraft: CalendarEvent

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                SegmentedPills(options: [(Kind.todo, "To-do"), (Kind.event, "Event")], selection: $kind)
                    .frame(maxWidth: 220)
                HStack {
                    Button("Cancel") { dismiss() }
                        .font(.geist(16, relativeTo: .body))
                        .foregroundStyle(Color.bxMuted)
                        .frame(minHeight: Spacing.tapTarget)
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 4)
            switch kind {
            case .todo:
                NewTodoSheet(draft: todoDraft, showsTitle: false)
            case .event:
                EventEditorSheet(event: eventDraft, isNew: true, showsTitle: false)
            }
        }
        .background(Color.bxBg)
        .animation(Motion.fill, value: kind)
    }
}
