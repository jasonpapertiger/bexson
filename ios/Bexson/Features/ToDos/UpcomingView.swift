import SwiftUI

/// Things-style Upcoming: from tomorrow on, one section per day (big date number + day name),
/// calendar events as small lines (Phase 2) above that day's to-dos. The next 7 days always show,
/// even when empty; after that only days that have something.
struct UpcomingView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private let calendar = Calendar.current
    private let alwaysShownDays = 7

    private struct Day: Identifiable {
        let date: Date
        let todos: [Todo]
        var id: Date { date }
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { router.back() })

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.bxAccent)
                            .accessibilityHidden(true)
                        Text("Upcoming")
                            .bxType(.greeting)
                            .foregroundStyle(Color.bxInk)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    ForEach(days) { day in
                        DaySection(date: day.date, todos: day.todos)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
            .refreshable { await model.loadAll() }
        }
    }

    /// Open to-dos due tomorrow or later, grouped by day.
    private var days: [Day] {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        var byDay: [Date: [Todo]] = [:]
        for todo in model.todos where !todo.isDone {
            guard let due = todo.due, due >= tomorrow else { continue }
            byDay[calendar.startOfDay(for: due), default: []].append(todo)
        }
        var dates = Set(byDay.keys)
        for offset in 0..<alwaysShownDays {
            if let date = calendar.date(byAdding: .day, value: offset, to: tomorrow) { dates.insert(date) }
        }
        return dates.sorted().map { Day(date: $0, todos: (byDay[$0] ?? []).sortedByUrgency()) }
    }
}

private struct DaySection: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @ScaledMetric(relativeTo: .title) private var dateColumn: CGFloat = 42
    let date: Date
    let todos: [Todo]

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: date).day ?? 0
        let weekday = date.formatted(.dateTime.weekday(.wide))
        if days < 7 { return weekday }
        return "\(weekday) · \(date.formatted(.dateTime.month(.abbreviated)))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // Fixed-width column with tabular digits, so day names line up for 1- and 2-digit dates.
                Text(date.formatted(.dateTime.day()))
                    .font(.geist(30, .medium, relativeTo: .title))
                    .monospacedDigit()
                    .tracking(-0.6)
                    .foregroundStyle(todos.isEmpty ? Color.bxMuted : Color.bxInk)
                    .frame(width: dateColumn, alignment: .leading)
                Text(label)
                    .font(.geist(17, .medium, relativeTo: .headline))
                    .foregroundStyle(Color.bxMuted)
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Hairline() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            // Phase 2: calendar events go here as small one-line rows ("12:00 pm Rehearsal").

            ForEach(todos) { todo in
                UpcomingTodoRow(todo: todo)
            }
        }
        .padding(.top, todos.isEmpty ? 18 : 26)
        .padding(.bottom, todos.isEmpty ? 0 : 4)
    }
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
