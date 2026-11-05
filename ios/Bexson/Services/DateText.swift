import Foundation

/// Words for dates and times: relative days (Yesterday / Today / Tomorrow / Nov 20),
/// US 12-hour times in lowercase ("7:30 pm", following the device's 12/24-hour setting),
/// sentence case throughout.
enum DateText {
    static func relativeDay(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "Yesterday" }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: t) { return "Tomorrow" }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// "7:30 pm"
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "AM", with: "am")
            .replacingOccurrences(of: "PM", with: "pm")
    }

    /// "Wednesday, November 4"
    static func longDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// "Wed, Nov 4"
    static func shortDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Thu"
    static func weekdayShort(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated))
    }

    /// "Good morning" / "Good afternoon" / "Good evening"
    static func greeting(at date: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 4..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    enum DueState { case overdue, today, later, none }

    static func dueState(_ due: Date?, now: Date = .now, calendar: Calendar = .current) -> DueState {
        guard let due else { return .none }
        let startToday = calendar.startOfDay(for: now)
        if due < startToday { return .overdue }
        if calendar.isDate(due, inSameDayAs: now) { return .today }
        return .later
    }

    /// Oxford-free natural list: "Theo", "Theo and Wren", "Theo, Wren and Sam".
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        default: names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }
}
