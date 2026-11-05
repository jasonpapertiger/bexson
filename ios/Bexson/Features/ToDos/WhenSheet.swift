import SwiftUI

/// "When?" — Today ★, Tomorrow, a month grid starting this week, Anytime,
/// a built-in reminder, and Clear date.
struct WhenSheet: View {
    @Binding var todo: Todo
    let onClose: () -> Void

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Text("When?")
                    .font(.geist(17, .medium, relativeTo: .headline))
                    .foregroundStyle(Color.bxInk)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.bxInk)
                            .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                            .background(Color.bxDeep, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
            }
            .frame(minHeight: Spacing.tapTarget)

            WhenRow(title: "Today", detail: nil, isSelected: isSelected(today)) {
                TodayStar()
            } action: { pick(today) }

            WhenRow(title: "Tomorrow", detail: DateText.weekdayShort(tomorrow), isSelected: isSelected(tomorrow)) {
                Image(systemName: "sunrise.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.bxTomorrow)
                    .frame(width: 22, height: 22)
            } action: { pick(tomorrow) }

            monthGrid
                .padding(.top, 6)
                .padding(.bottom, 2)

            WhenRow(title: "Anytime", detail: "No date", isSelected: todo.dueDate == nil) {
                Image(systemName: "circle.dashed")
                    .font(.system(size: 19))
                    .foregroundStyle(Color.bxMuted)
                    .frame(width: 22, height: 22)
            } action: { pick(nil) }

            Rectangle().fill(Color.bxLine).frame(height: 1).padding(.horizontal, 6).padding(.vertical, 6)

            reminderRow

            Button {
                pick(nil)
            } label: {
                Text("Clear date")
                    .font(.geist(16, .medium, relativeTo: .body))
                    .foregroundStyle(Color.bxDueOverdue)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.bxDueOverdueBg, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 10)
            .disabled(todo.dueDate == nil && todo.remindAt == nil)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.dialog, style: .continuous))
        .shadow(color: Color.black.opacity(0.28), radius: 30, y: 24)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    // MARK: Month grid

    private var monthGrid: some View {
        let weeks = gridWeeks
        return VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.geistMono(11, relativeTo: .caption2))
                        .foregroundStyle(Color.bxMuted)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            .padding(.bottom, 2)

            ForEach(weeks.indices, id: \.self) { w in
                HStack(spacing: 0) {
                    ForEach(weeks[w], id: \.self) { day in
                        dayCell(day)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(_ day: Date) -> some View {
        let isPast = day < today
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let selected = isSelected(day)
        let isFirstOfMonth = calendar.component(.day, from: day) == 1
        Button { pick(day) } label: {
            ZStack {
                if selected { Circle().fill(Color.bxInk).frame(width: 40, height: 40) }
                if isToday && !selected {
                    TodayStar(size: 18)
                } else if !isPast {
                    Text(isFirstOfMonth ? day.formatted(.dateTime.month(.abbreviated)) : day.formatted(.dateTime.day()))
                        .font(.geist(isFirstOfMonth ? 13 : 16, selected ? .medium : .regular, relativeTo: .body))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Color.bxOnInk : Color.bxInk)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isPast)
        .accessibilityHidden(isPast)
        .accessibilityLabel(isToday ? "Today, \(day.formatted(.dateTime.month(.wide).day()))" : day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Reminder

    @ViewBuilder
    private var reminderRow: some View {
        if todo.remindAt != nil {
            HStack(spacing: 12) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.bxAccent)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                HStack(spacing: 5) {
                    Text("Remind me at")
                    Text(todo.remindAt.map { DateText.time($0) } ?? "")
                        .monospacedDigit()
                        .underline(color: .bxLine)
                        .overlay {
                            // The system picker stays tappable but invisible, so the row reads in Geist.
                            DatePicker("Reminder time", selection: reminderTime, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .opacity(0.02)
                        }
                }
                .font(.geist(17, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                DeepPill(minHeight: 36, horizontal: EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)) {
                    todo.remindAt = nil
                } label: {
                    Text("Remove")
                }
                .accessibilityLabel("Remove reminder")
            }
            .padding(.leading, 6)
            .frame(minHeight: 46)
        } else {
            Button {
                let base = todo.due ?? today
                if todo.dueDate == nil { todo.dueDate = DayString.string(from: base) }
                todo.remindAt = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bell")
                        .font(.system(size: 16))
                        .frame(width: 22)
                    Text("Add reminder").font(.geist(17, relativeTo: .body))
                    Spacer()
                }
                .foregroundStyle(Color.bxInk72)
                .padding(.horizontal, 6)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// Changes the time of day, keeping the reminder on the due date.
    private var reminderTime: Binding<Date> {
        Binding {
            todo.remindAt ?? .now
        } set: { newValue in
            let parts = calendar.dateComponents([.hour, .minute], from: newValue)
            let base = todo.due ?? today
            todo.remindAt = calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: base)
        }
    }

    // MARK: Helpers

    private var today: Date { calendar.startOfDay(for: .now) }
    private var tomorrow: Date { calendar.date(byAdding: .day, value: 1, to: today) ?? today }

    private func isSelected(_ day: Date) -> Bool {
        guard let due = todo.due else { return false }
        return calendar.isDate(due, inSameDayAs: day)
    }

    /// Picking a day keeps any reminder's time of day; "Anytime" clears both.
    private func pick(_ day: Date?) {
        if let day {
            todo.dueDate = DayString.string(from: day)
            if let remind = todo.remindAt {
                let parts = calendar.dateComponents([.hour, .minute], from: remind)
                todo.remindAt = calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: day)
            }
        } else {
            todo.dueDate = nil
            todo.remindAt = nil
        }
        onClose()
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.shortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Five weeks starting with the current week.
    private var gridWeeks: [[Date]] {
        let weekday = calendar.component(.weekday, from: today)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
        return (0..<5).map { w in
            (0..<7).compactMap { calendar.date(byAdding: .day, value: w * 7 + $0, to: start) }
        }
    }
}

private struct WhenRow<Icon: View>: View {
    let title: String
    let detail: String?
    let isSelected: Bool
    @ViewBuilder var icon: Icon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon.accessibilityHidden(true)
                Text(title)
                    .font(.geist(17, isSelected ? .medium : .regular, relativeTo: .body))
                    .foregroundStyle(Color.bxInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let detail {
                    Text(detail).font(.geistMono(12, relativeTo: .caption)).foregroundStyle(Color.bxMuted)
                }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 46)
            .background(isSelected ? Color.bxHover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("When? · Light") {
    @Previewable @State var todo = SampleData.todos[3]
    PreviewHost { WhenSheet(todo: $todo, onClose: {}).padding(24) }
}

#Preview("When? · Dark") {
    @Previewable @State var todo = SampleData.todos[3]
    PreviewHost(scheme: .dark) { WhenSheet(todo: $todo, onClose: {}).padding(24) }
}
