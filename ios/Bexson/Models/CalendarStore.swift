import Foundation
import Observation
import SwiftUI

/// A connected calendar (fake integration until Phase 2 connects Google Calendar and EventKit).
struct EventCalendar: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    /// Hex color, from the list color set.
    var color: String
    /// "Google", "iCloud", "Subscribed"
    var source: String
    var account: String?
    var isReadOnly: Bool

    var swatch: Color { Color(hexString: color) ?? .bxAccent }
    var sourceLine: String { [source, account].compactMap { $0 }.joined(separator: " · ") }
}

struct CalendarEvent: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var calendarID: UUID
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String
    var notes: String
    /// Who the event is for.
    var forIDs: [UUID]
    /// Who's doing drop-off and pickup.
    var driverID: UUID?
    /// Minutes before start; nil = no alert.
    var alertMinutes: Int?

    var day: Date { Calendar.current.startOfDay(for: start) }
}

/// Calendars and events. Changes save on this phone; Phase 2 swaps this for the real sync.
@Observable
@MainActor
final class CalendarStore {
    static let shared = CalendarStore()

    private(set) var calendars: [EventCalendar] = []
    /// Sorted by start; all-day first within a day.
    private(set) var events: [CalendarEvent] = []
    var hiddenCalendarIDs: Set<UUID> = [] {
        didSet { saveHidden() }
    }

    @ObservationIgnored private var isPrepared = false
    @ObservationIgnored private var isEphemeral = false

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("calendar-demo.json")
    }

    private struct Snapshot: Codable {
        var calendars: [EventCalendar]
        var events: [CalendarEvent]
    }

    // MARK: Setup

    /// Loads saved events, or creates the sample calendars the first time.
    /// `ephemeral` (demo mode) starts fresh every launch and never writes to disk.
    func prepare(people: [Person], me: Person?, ephemeral: Bool) {
        guard !isPrepared, !people.isEmpty else { return }
        isPrepared = true
        isEphemeral = ephemeral
        if !ephemeral, let data = try? Data(contentsOf: Self.fileURL),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            calendars = snapshot.calendars
            setEvents(snapshot.events)
        } else {
            let sample = SampleCalendar.make(people: people, me: me)
            calendars = sample.calendars
            setEvents(sample.events)
            save()
        }
        if let raw = UserDefaults.standard.array(forKey: "calendar.hidden") as? [String] {
            hiddenCalendarIDs = Set(raw.compactMap(UUID.init(uuidString:)))
        }
    }

    // MARK: Lookups

    func calendar(_ id: UUID) -> EventCalendar? { calendars.first { $0.id == id } }
    func event(_ id: UUID) -> CalendarEvent? { events.first { $0.id == id } }
    var writableCalendars: [EventCalendar] { calendars.filter { !$0.isReadOnly } }

    /// Visible events on a day: all-day first, then by start time.
    func events(on day: Date) -> [CalendarEvent] {
        let calendar = Calendar.current
        return events.filter { !hiddenCalendarIDs.contains($0.calendarID) && calendar.isDate($0.start, inSameDayAs: day) }
    }

    /// Visible events grouped by day, for a range (one pass).
    func eventsByDay(from start: Date, to end: Date) -> [Date: [CalendarEvent]] {
        var result: [Date: [CalendarEvent]] = [:]
        for event in events where event.start >= start && event.start < end && !hiddenCalendarIDs.contains(event.calendarID) {
            result[event.day, default: []].append(event)
        }
        return result
    }

    // MARK: Changes

    func save(_ event: CalendarEvent) {
        if let index = events.firstIndex(where: { $0.id == event.id }) {
            var updated = events
            updated[index] = event
            setEvents(updated)
        } else {
            setEvents(events + [event])
        }
        save()
    }

    func delete(_ id: UUID) {
        setEvents(events.filter { $0.id != id })
        save()
    }

    func toggleVisibility(_ id: UUID) {
        if hiddenCalendarIDs.contains(id) { hiddenCalendarIDs.remove(id) } else { hiddenCalendarIDs.insert(id) }
    }

    /// Clears everything (sign-out).
    func reset() {
        calendars = []
        events = []
        isPrepared = false
    }

    private func setEvents(_ list: [CalendarEvent]) {
        events = list.sorted { lhs, rhs in
            let calendar = Calendar.current
            if !calendar.isDate(lhs.start, inSameDayAs: rhs.start) { return lhs.start < rhs.start }
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            return lhs.start < rhs.start
        }
    }

    private func save() {
        guard !isEphemeral else { return }
        let snapshot = Snapshot(calendars: calendars, events: events)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private func saveHidden() {
        UserDefaults.standard.set(hiddenCalendarIDs.map(\.uuidString), forKey: "calendar.hidden")
    }
}

// MARK: - Sample data (the fake integration)

enum SampleCalendar {
    static func make(people: [Person], me: Person?) -> (calendars: [EventCalendar], events: [CalendarEvent]) {
        let parents = people.filter(\.isParent).sorted { $0.sort < $1.sort }
        let kids = people.filter { !$0.isParent }.sorted { $0.sort < $1.sort }
        let p1 = me ?? parents.first
        let p2 = parents.first { $0.id != p1?.id }
        let k1 = kids.first
        let k2 = kids.dropFirst().first

        let family = EventCalendar(id: UUID(), name: "Family", color: ListColor.teal.rawValue, source: "Google",
                                   account: p1?.email, isReadOnly: false)
        let mine = EventCalendar(id: UUID(), name: p1?.displayName ?? "Me", color: ListColor.blue.rawValue, source: "Google",
                                 account: p1?.email, isReadOnly: false)
        let theirs = EventCalendar(id: UUID(), name: p2?.displayName ?? "Partner", color: ListColor.pink.rawValue,
                                   source: "iCloud", account: p2?.email, isReadOnly: false)
        let school = EventCalendar(id: UUID(), name: "School", color: ListColor.orange.rawValue, source: "Subscribed",
                                   account: "Riverside Elementary", isReadOnly: true)
        let birthdays = EventCalendar(id: UUID(), name: "Birthdays", color: "#E3C042", source: "Google",
                                      account: p1?.email, isReadOnly: true)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var events: [CalendarEvent] = []

        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func add(_ cal: EventCalendar, _ title: String, day: Int, _ hour: Int, _ minute: Int = 0, minutes: Int = 60,
                 for who: [Person?] = [], driver: Person? = nil, location: String = "", notes: String = "",
                 alert: Int? = nil) {
            let start = at(day, hour, minute)
            events.append(CalendarEvent(id: UUID(), calendarID: cal.id, title: title, start: start,
                                        end: start.addingTimeInterval(TimeInterval(minutes * 60)), isAllDay: false,
                                        location: location, notes: notes, forIDs: who.compactMap { $0?.id },
                                        driverID: driver?.id, alertMinutes: alert))
        }
        func allDay(_ cal: EventCalendar, _ title: String, day: Int, for who: [Person?] = []) {
            let start = at(day, 0)
            events.append(CalendarEvent(id: UUID(), calendarID: cal.id, title: title, start: start,
                                        end: start.addingTimeInterval(86_400), isAllDay: true, location: "", notes: "",
                                        forIDs: who.compactMap { $0?.id }, driverID: nil, alertMinutes: nil))
        }
        let k1Name = k1?.displayName ?? "the kids"
        let everyone: [Person?] = people.map { Optional($0) }

        // Today: a busy day.
        allDay(birthdays, "Nana's birthday", day: 0)
        allDay(school, "Pajama day at school", day: 0, for: [k2])
        add(family, "School drop-off", day: 0, 8, 15, minutes: 20, for: [k1, k2], driver: p2)
        add(mine, "Weekly team kickoff", day: 0, 9, 30, minutes: 45, location: "Zoom")
        add(mine, "Lunch with Alex", day: 0, 12, 0, location: "Café Grumpy")
        add(family, "Soccer practice", day: 0, 15, 30, minutes: 90, for: [k1], driver: p2,
            location: "Riverside Field, field 3",
            notes: "\(k1Name) needs the blue jersey, shin guards and cleats.", alert: 30)
        add(family, "Piano lesson", day: 0, 17, 0, minutes: 45, for: [k2], driver: p1, location: "Ms. Lee's studio")
        add(family, "Dinner at Nana's", day: 0, 18, 30, minutes: 120, for: everyone, location: "Nana's house")
        add(family, "Trash and recycling out", day: 0, 20, 0, minutes: 15, for: [p1])
        add(theirs, "Call with Grandpa", day: 0, 21, 0, minutes: 30, for: [p2])

        // Tomorrow
        allDay(school, "Picture day", day: 1, for: [k1])
        add(family, "School drop-off", day: 1, 8, 15, minutes: 20, for: [k1, k2], driver: p1)
        add(family, "Swim lesson", day: 1, 10, 0, minutes: 45, for: [k2], driver: p2, location: "Y pool")
        add(family, "Date night", day: 1, 19, 0, minutes: 150, for: [p1, p2], location: "Lucali")

        // Day 2
        add(family, "Farmers market", day: 2, 9, 0, minutes: 90, for: everyone)
        add(family, "Maya's birthday party", day: 2, 12, 0, minutes: 120, for: [k2], driver: p1,
            location: "Bounce Planet", notes: "Gift is in the hall closet.")
        add(family, "Soccer game", day: 2, 14, 0, minutes: 90, for: [k1], driver: p2, location: "Riverside Field")

        // Day 3: the busiest day
        add(mine, "Gym", day: 3, 7, 0)
        add(family, "School drop-off", day: 3, 8, 15, minutes: 20, for: [k1, k2], driver: p2)
        add(mine, "Weekly team kickoff", day: 3, 9, 30, minutes: 45, location: "Zoom")
        add(family, "Dentist", day: 3, 11, 0, for: [k1], driver: p1, location: "Dr. Patel, 5th Ave", alert: 60)
        add(theirs, "Grocery pickup", day: 3, 12, 0, minutes: 30, for: [p2], location: "Whole Foods")
        add(mine, "Design review", day: 3, 13, 0, minutes: 60)
        add(family, "Soccer practice", day: 3, 15, 30, minutes: 90, for: [k1], driver: p2, location: "Riverside Field, field 3")
        add(family, "Piano lesson", day: 3, 16, 30, minutes: 45, for: [k2], driver: p1)
        add(school, "Parent-teacher conference", day: 3, 17, 0, minutes: 20, for: [k1], location: "Room 204")
        add(family, "Family dinner", day: 3, 18, 0, for: everyone)
        add(school, "PTA meeting", day: 3, 19, 30, location: "School library")
        add(family, "Trash and recycling out", day: 3, 20, 0, minutes: 15, for: [p1])

        // Later
        allDay(school, "Field trip: Natural History Museum", day: 5, for: [k1])
        add(family, "Soccer practice", day: 5, 15, 30, minutes: 90, for: [k1], driver: p1, location: "Riverside Field, field 3")
        add(theirs, "Book club", day: 6, 19, 30, minutes: 120, for: [p2])
        add(family, "Flu shots", day: 8, 10, 0, minutes: 45, for: [k1, k2], driver: p2, location: "CityMD")
        allDay(birthdays, "\(k1?.displayName ?? "Theo")'s best friend's birthday", day: 9)
        add(mine, "Quarterly planning", day: 10, 10, 0, minutes: 180)
        add(family, "Soccer practice", day: 10, 15, 30, minutes: 90, for: [k1], driver: p2, location: "Riverside Field, field 3")
        allDay(school, "No school: teacher training", day: 12, for: [k1, k2])
        add(family, "Haircuts", day: 13, 11, 0, minutes: 60, for: [k1, k2], driver: p1)
        allDay(family, "Thanksgiving at Nana's", day: 20, for: everyone)

        return ([family, mine, theirs, school, birthdays], events)
    }
}
