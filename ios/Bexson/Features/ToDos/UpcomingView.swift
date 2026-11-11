import SwiftUI

/// Upcoming (calendar + to-dos in one place): month title, this week's strip (dots for busy days),
/// calendar filters, then day sections with that day's events and to-dos.
/// Events come from the connected calendars (a sample integration until Phase 2).
struct UpcomingView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var selection = BulkSelection()
    @State private var addsItem = false

    private let calendar = Calendar.current

    var body: some View {
        let store = CalendarStore.shared
        VStack(spacing: 0) {
            TopBar(onBack: { router.back() }) {
                PlusButton(label: "Add a to-do or event") {
                    Task {
                        _ = await model.defaultList()
                        addsItem = true
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text(selectedDay.formatted(.dateTime.month(.wide)))
                            .bxType(.greeting)
                            .foregroundStyle(Color.bxInk)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        do {
                            Button {
                                withAnimation(Motion.fill) { selectedDay = calendar.startOfDay(for: .now) }
                            } label: {
                                Text("Today")
                                    .font(.geist(14, .medium, relativeTo: .subheadline))
                                    .foregroundStyle(Color.bxInk)
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 36)
                                    .background(Color.bxSurface, in: Capsule())
                                    .bxPill(Capsule())
                                    .frame(minHeight: Spacing.tapTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityHint("Jumps back to today")
                        }
                    }
                    .frame(minHeight: Spacing.tapTarget)

                    WeekStrip(selectedDay: $selectedDay)
                        .padding(.horizontal, -6)
                        .padding(.top, 10)
                        // Swipe the strip to see the next or previous week.
                        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                            guard abs(value.translation.width) > 50,
                                  abs(value.translation.width) > abs(value.translation.height) else { return }
                            let step = value.translation.width < 0 ? 7 : -7
                            if let moved = calendar.date(byAdding: .day, value: step, to: selectedDay) {
                                withAnimation(Motion.fill) { selectedDay = moved }
                            }
                        })

                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(store.calendars) { cal in
                                let on = !store.hiddenCalendarIDs.contains(cal.id)
                                Button { withAnimation(Motion.fill) { store.toggleVisibility(cal.id) } } label: {
                                    HStack(spacing: 7) {
                                        RoundedRectangle(cornerRadius: 3).fill(cal.swatch)
                                            .frame(width: 9, height: 9).opacity(on ? 1 : 0.35)
                                        Text(cal.name)
                                    }
                                    .font(.geist(14, relativeTo: .subheadline))
                                    .foregroundStyle(on ? Color.bxInk : Color.bxMuted)
                                    .padding(.leading, 9).padding(.trailing, 11)
                                    .frame(minHeight: 32)
                                    .background(on ? Color.bxSurface : Color.clear, in: Capsule())
                                    .overlay(Capsule().stroke(on ? Color.bxPillRing : .clear, lineWidth: 1))
                                    .frame(minHeight: Spacing.tapTarget)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(cal.name) calendar")
                                .accessibilityValue(on ? "Shown" : "Hidden")
                            }
                        }
                        .padding(.horizontal, Spacing.page)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -Spacing.page)
                    .padding(.top, 6)

                    if store.access == .denied {
                        CalendarAccessCard().padding(.top, 16)
                    }

                    ForEach(sectionDays, id: \.self) { day in
                        CalendarDaySection(day: day, selection: selection)
                            .padding(.top, 20)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, 8)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .bottom) { BottomFade().ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .bottom) {
            if selection.isActive {
                BulkActionBar(selection: selection)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Motion.fill, value: selection.isActive)
        .onChange(of: selection.isActive) { _, active in router.isSelecting = active }
        .onDisappear { selection.clear(); router.isSelecting = false }
        .sheet(isPresented: $addsItem) {
            AddItemSheet(todoDraft: todoDraft, eventDraft: .draft(on: selectedDay))
                .presentationDetents([.large])
                .presentationBackground(Color.bxBg)
        }
    }

    /// A new to-do on the selected day, in the first list.
    private var todoDraft: Todo {
        var draft = model.makeDraft(in: model.lists.first?.id ?? UUID())
        draft.dueDate = DayString.string(from: selectedDay)
        return draft
    }

    /// The selected day and the 13 after it, then later days that have something (up to 3 months).
    private var sectionDays: [Date] {
        let fixed = (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: selectedDay) }
        guard let after = calendar.date(byAdding: .day, value: 14, to: selectedDay),
              let limit = calendar.date(byAdding: .month, value: 3, to: selectedDay) else { return fixed }
        var later = Set(CalendarStore.shared.eventsByDay(from: after, to: limit).keys)
        for todo in model.todos where !todo.isDone {
            if let due = todo.due, due >= after, due < limit { later.insert(calendar.startOfDay(for: due)) }
        }
        return fixed + later.sorted()
    }
}

private struct WeekStrip: View {
    @Binding var selectedDay: Date
    private let calendar = Calendar.current

    var body: some View {
        let store = CalendarStore.shared
        let range = (days.first ?? .now, calendar.date(byAdding: .day, value: 1, to: days.last ?? .now) ?? .now)
        let byDay = store.eventsByDay(from: range.0, to: range.1)
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDateInToday(day)
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isPast = day < calendar.startOfDay(for: .now)
                let dots = Array(Set((byDay[day] ?? []).map(\.calendarID))).prefix(3)
                Button {
                    withAnimation(Motion.fill) { selectedDay = day }
                } label: {
                    VStack(spacing: 3) {
                        Text(DateText.weekdayShort(day))
                            .font(.geistMono(11, relativeTo: .caption2))
                            .foregroundStyle(Color.bxMuted)
                        Text(day.formatted(.dateTime.day()))
                            .font(.geist(16, isToday ? .semibold : .regular, relativeTo: .body))
                            .foregroundStyle(isToday ? Color.bxOnInk : (isPast ? Color.bxMuted : Color.bxInk))
                            .frame(width: 34, height: 34)
                            .background {
                                if isToday {
                                    Circle().fill(Color.bxInk)
                                } else if isSelected {
                                    Circle().strokeBorder(Color.bxInk72, lineWidth: 1.5)
                                }
                            }
                        HStack(spacing: 3) {
                            ForEach(Array(dots), id: \.self) { id in
                                Circle().fill(store.calendar(id)?.swatch ?? .bxMuted).frame(width: 4, height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityValue((byDay[day]?.count).map { $0 == 1 ? "1 event" : "\($0) events" } ?? "No events")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("This week")
    }

    private var days: [Date] {
        let anchor = calendar.startOfDay(for: selectedDay)
        let weekday = calendar.component(.weekday, from: anchor)
        let start = calendar.date(byAdding: .day, value: -(weekday - calendar.firstWeekday + 7) % 7, to: anchor) ?? anchor
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}

private struct CalendarDaySection: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let day: Date
    let selection: BulkSelection
    private let calendar = Calendar.current

    var body: some View {
        let events = CalendarStore.shared.events(on: day)
        let now = Date.now
        let nextID = events.first { !$0.isAllDay && $0.end > now && calendar.isDateInToday($0.start) }?.id
        let todos = model.todos.filter { !$0.isDone && $0.due.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
            .sortedByUrgency()
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: title, detail: detail)
            if events.isEmpty && todos.isEmpty {
                Button { router.eventSheet = .edit(.draft(on: day), isNew: true) } label: {
                    Text("Nothing planned")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                        .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Adds an event on this day")
            } else {
                VStack(spacing: 0) {
                    ForEach(events) { event in
                        SelectableRow(isSelecting: selection.isActive, isSelected: selection.eventIDs.contains(event.id),
                                      toggle: { selection.toggleEvent(event.id) }) {
                            EventRow(event: event, isNext: event.id == nextID,
                                     isPast: !event.isAllDay && event.end < now)
                        }
                    }
                }
                .padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(todos) { todo in
                        SelectableRow(isSelecting: selection.isActive, isSelected: selection.todoIDs.contains(todo.id),
                                      toggle: { selection.toggleTodo(todo.id) }) {
                            UpcomingTodoRow(todo: todo)
                        }
                    }
                }
                .padding(.top, events.isEmpty ? 0 : 2)
            }
        }
    }

    private var title: String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide))
    }

    private var detail: String {
        if calendar.isDateInToday(day) || calendar.isDateInTomorrow(day) { return DateText.shortDay(day) }
        return day.formatted(.dateTime.month(.abbreviated).day())
    }
}

#Preview("Upcoming · Light") {
    PreviewHost { UpcomingView() }
}

/// Compact row: checkbox, title (bell if a reminder is set), list and time underneath, person on the right.
private struct UpcomingTodoRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let todo: Todo

    private var subtitle: String {
        var parts: [String] = []
        if let list = model.list(todo.listID) { parts.append(list.name) }
        if let remind = todo.remindAt { parts.append(DateText.time(remind)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            CheckRing(isDone: todo.isDone, title: todo.title) {
                withAnimation(Motion.sheet) { model.toggleDone(todo) }
            }
            .padding(.leading, -12)

            Button {
                guard !SwipeGuard.justSwiped else { return }
                router.openTodoID = todo.id
                router.go(.list(todo.listID))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(todo.title)
                            .font(.geist(17, relativeTo: .body))
                            .foregroundStyle(Color.bxInk)
                            .multilineTextAlignment(.leading)
                        if todo.remindAt != nil {
                            Image(systemName: "bell")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.bxMuted)
                                .accessibilityLabel("Reminder set")
                        }
                    }
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.geist(13, relativeTo: .footnote))
                            .foregroundStyle(Color.bxMuted)
                            .lineLimit(1)
                    }
                }
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the to-do to edit")

            AssigneeAvatarMenu(todo: todo, size: 24)
        }
        .padding(.vertical, 2)
    }
}
