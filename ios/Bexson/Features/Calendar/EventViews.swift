import SwiftUI

// MARK: - Shared text

enum EventText {
    /// "3:30 pm" or "All day"
    static func startLabel(_ event: CalendarEvent) -> String {
        event.isAllDay ? "All day" : DateText.time(event.start)
    }

    /// "Today · 3:30 – 5:00 pm"
    static func whenLine(_ event: CalendarEvent) -> String {
        let day = DateText.relativeDay(event.start)
        if event.isAllDay { return "\(day) · All day" }
        return "\(day) · \(DateText.time(event.start)) – \(DateText.time(event.end))"
    }

    static func alertLabel(_ minutes: Int?) -> String {
        guard let minutes else { return "No alert" }
        switch minutes {
        case 0: return "At start time"
        case 60: return "1 hour before"
        case 1440: return "1 day before"
        default: return "\(minutes) min before"
        }
    }

    static let alertOptions: [Int?] = [nil, 0, 10, 30, 60, 1440]
}

// MARK: - Compact row (Today, Calendar)

/// One line: calendar color bar, title, who it's for, start time. Tapping opens the event.
struct EventRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let event: CalendarEvent
    var isNext = false
    var isPast = false

    var body: some View {
        if event.isAllDay { allDayBanner } else { timedRow }
    }

    /// All-day: a soft strip tinted with the calendar's color, no time. The title lines up with timed rows.
    private var allDayBanner: some View {
        let swatch = CalendarStore.shared.calendar(event.calendarID)?.swatch ?? .bxMuted
        return Button { if !SwipeGuard.justSwiped { router.eventSheet = .detail(event.id) } } label: {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(swatch)
                    .frame(width: 8, height: 8)
                    .frame(width: 22)
                    .padding(.trailing, 14)
                Text(event.title)
                    .font(.geist(15, .medium, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                HStack(spacing: -5) {
                    ForEach(event.forIDs.prefix(3), id: \.self) { id in
                        if let person = model.person(id) { PersonAvatar(person: person, size: 20, ring: .bxBg) }
                    }
                }
                .padding(.trailing, 10)
            }
            .frame(minHeight: 34)
            .background(swatch.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title), all day")
        .accessibilityHint("Opens the event")
        .accessibilityAddTraits(.isButton)
    }

    private var timedRow: some View {
        let store = CalendarStore.shared
        return Button { if !SwipeGuard.justSwiped { router.eventSheet = .detail(event.id) } } label: {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(store.calendar(event.calendarID)?.swatch ?? .bxMuted)
                    .frame(width: 3)
                    .padding(.vertical, 7)
                    .frame(width: 22)
                    .padding(.trailing, 14)
                Text(event.title)
                    .font(.geist(15, isNext ? .semibold : .regular, relativeTo: .subheadline))
                    .foregroundStyle(isPast ? Color.bxMuted : Color.bxInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if isNext {
                    Text("Next")
                        .font(.geistMono(11, relativeTo: .caption2))
                        .foregroundStyle(Color.bxAccentTintText)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.bxAccentTint, in: RoundedRectangle(cornerRadius: 4))
                        .padding(.leading, 6)
                }
                Spacer(minLength: 8)
                HStack(spacing: -5) {
                    ForEach(event.forIDs.prefix(3), id: \.self) { id in
                        if let person = model.person(id) { PersonAvatar(person: person, size: 20, ring: .bxBg) }
                    }
                }
                .padding(.trailing, 10)
                Text(EventText.startLabel(event))
                    .font(.geistMono(12, relativeTo: .caption))
                    .foregroundStyle(Color.bxMuted)
                    .frame(width: 58, alignment: .trailing)
            }
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isPast ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title), \(EventText.startLabel(event))\(isNext ? ", next" : "")")
        .accessibilityHint("Opens the event")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Small line (Upcoming, Things-style)

/// "3:30 pm Soccer practice": time in the calendar's color, smaller than to-dos.
struct EventLine: View {
    @Environment(Router.self) private var router
    let event: CalendarEvent

    var body: some View {
        let color = CalendarStore.shared.calendar(event.calendarID)?.swatch ?? .bxMuted
        Button { if !SwipeGuard.justSwiped { router.eventSheet = .detail(event.id) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(EventText.startLabel(event))
                    .font(.geist(14, .medium, relativeTo: .footnote))
                    .foregroundStyle(color)
                Text(event.title)
                    .font(.geist(14, relativeTo: .footnote))
                    .foregroundStyle(Color.bxInk72)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(event.title), \(EventText.startLabel(event))")
    }
}

// MARK: - Detail sheet

struct EventDetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let eventID: UUID

    var body: some View {
        let store = CalendarStore.shared
        if let event = store.event(eventID) {
            let cal = store.calendar(event.calendarID)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3).fill(cal?.swatch ?? .bxMuted).frame(width: 10, height: 10)
                        Text([cal.map { "\($0.name) calendar" }, cal?.source].compactMap { $0 }.joined(separator: " · "))
                            .font(.geistMono(12, relativeTo: .caption))
                            .foregroundStyle(Color.bxMuted)
                        Spacer()
                        if cal?.isReadOnly == false {
                            CircleIconButton(systemName: "pencil", label: "Edit event") {
                                router.eventSheet = .edit(event, isNew: false)
                            }
                        }
                        CircleIconButton(systemName: "xmark", label: "Close") { dismiss() }
                    }
                    .padding(.trailing, -8)

                    Text(event.title)
                        .font(.geist(28, .medium, relativeTo: .title))
                        .tracking(-0.6)
                        .foregroundStyle(Color.bxInk)
                        .padding(.top, 10)
                        .accessibilityAddTraits(.isHeader)
                    Text(EventText.whenLine(event))
                        .font(.geist(17, relativeTo: .body))
                        .foregroundStyle(Color.bxInk)
                        .padding(.top, 6)

                    VStack(spacing: 0) {
                        if !event.location.isEmpty {
                            DetailRow(icon: "mappin.and.ellipse") {
                                Text(event.location)
                                Spacer()
                                Button {
                                    let q = event.location.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                                    if let url = URL(string: "maps://?q=\(q)") { openURL(url) }
                                } label: {
                                    Text("Directions").font(.geist(15, .medium, relativeTo: .subheadline))
                                        .foregroundStyle(Color.bxAccentText)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        let who = event.forIDs.compactMap { model.person($0) }
                        if !who.isEmpty {
                            DetailRow(icon: "person") {
                                Text(who.count == model.people.count ? "Everyone" : DateText.list(who.map(\.displayName)))
                                Spacer()
                                HStack(spacing: -5) {
                                    ForEach(who.prefix(4)) { PersonAvatar(person: $0, size: 26, ring: .bxSurface) }
                                }
                            }
                        }
                        if let driver = model.person(event.driverID) {
                            DetailRow(icon: "car") {
                                Text("Drop-off and pickup") + Text(" · \(driver.displayName)").foregroundStyle(Color.bxMuted)
                                Spacer()
                                PersonAvatar(person: driver, size: 26)
                            }
                        }
                        DetailRow(icon: "bell", showsDivider: !event.notes.isEmpty) {
                            Text(EventText.alertLabel(event.alertMinutes).replacingOccurrences(of: " before", with: " before").capitalizedFirst)
                            Spacer()
                        }
                    }
                    .padding(.top, 18)
                    .overlay(alignment: .top) { Hairline().padding(.top, 18) }

                    if !event.notes.isEmpty {
                        Text("NOTES").bxType(.label).foregroundStyle(Color.bxMuted).padding(.top, 22)
                        Text(event.notes)
                            .font(.geist(16, relativeTo: .body))
                            .foregroundStyle(Color.bxInk)
                            .padding(.top, 8)
                    }

                    if cal?.isReadOnly == true {
                        Text("This calendar is read-only. Edit it in \(cal?.account ?? cal?.source ?? "its app").")
                            .bxType(.meta).foregroundStyle(Color.bxMuted)
                            .padding(.top, 22)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
            .background(Color.bxSurface)
        } else {
            Color.bxSurface.onAppear { dismiss() }
        }
    }
}

private struct DetailRow<Content: View>: View {
    let icon: String
    var showsDivider = true
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(Color.bxMuted)
                .frame(width: 20)
                .accessibilityHidden(true)
            content
                .font(.geist(16, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
        }
        .frame(minHeight: 54)
        .overlay(alignment: .bottom) { if showsDivider { Hairline() } }
        .accessibilityElement(children: .combine)
    }
}

struct CircleIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.bxInk)
                .frame(width: 32, height: 32)
                .background(Color.bxDeep, in: Circle())
                .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Add / edit sheet

struct EventEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var event: CalendarEvent
    @State private var confirmsDelete = false
    @FocusState private var titleFocused: Bool
    let isNew: Bool
    private let showsTitle: Bool

    init(event: CalendarEvent, isNew: Bool, showsTitle: Bool = true) {
        _event = State(initialValue: event)
        self.isNew = isNew
        self.showsTitle = showsTitle
    }

    private var canSave: Bool {
        !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (event.isAllDay || event.end > event.start)
    }

    var body: some View {
        let store = CalendarStore.shared
        VStack(spacing: 0) {
            if showsTitle {
            HStack {
                Button("Cancel") { dismiss() }
                    .foregroundStyle(Color.bxMuted)
                Spacer()
                if showsTitle {
                    Text(isNew ? "New event" : "Edit event")
                        .font(.geist(17, .medium, relativeTo: .headline))
                        .foregroundStyle(Color.bxInk)
                }
                Spacer()
                Button("Save", action: save)
                    .font(.geist(16, .medium, relativeTo: .body))
                    .foregroundStyle(canSave ? Color.bxAccentText : Color.bxMuted)
                    .disabled(!canSave)
            }
            .font(.geist(16, relativeTo: .body))
            .frame(minHeight: Spacing.tapTarget)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Title", text: $event.title, axis: .vertical)
                        .font(.geist(24, .medium, relativeTo: .title2))
                        .foregroundStyle(Color.bxInk)
                        .tint(.bxAccent)
                        .focused($titleFocused)
                        .padding(.top, 12)
                        .padding(.bottom, 14)

                    EditorGroup {
                        EditorRow(icon: "square.fill", iconColor: store.calendar(event.calendarID)?.swatch) {
                            Text("Calendar")
                            Spacer()
                            Menu {
                                ForEach(store.writableCalendars) { cal in
                                    Button {
                                        event.calendarID = cal.id
                                    } label: {
                                        if cal.id == event.calendarID { Label(cal.name, systemImage: "checkmark") } else { Text(cal.name) }
                                    }
                                }
                            } label: {
                                Text(store.calendar(event.calendarID)?.name ?? "Choose")
                                    .foregroundStyle(Color.bxInk72)
                            }
                        }
                        EditorRow(icon: "sun.max") {
                            Toggle("All day", isOn: $event.isAllDay.animation(Motion.sheet))
                                .tint(.bxAccent)
                        }
                        EditorRow(icon: "calendar", showsDivider: !event.isAllDay) {
                            DatePicker(event.isAllDay ? "Date" : "Starts", selection: startBinding,
                                       displayedComponents: event.isAllDay ? [.date] : [.date, .hourAndMinute])
                                .tint(.bxAccent)
                        }
                        if !event.isAllDay {
                            EditorRow(icon: "clock", showsDivider: false) {
                                DatePicker("Ends", selection: $event.end, in: event.start..., displayedComponents: [.hourAndMinute])
                                    .tint(.bxAccent)
                            }
                        }
                    }

                    EditorGroup {
                        EditorRow(icon: "mappin.and.ellipse", showsDivider: false) {
                            TextField("Location", text: $event.location)
                                .tint(.bxAccent)
                        }
                    }
                    .padding(.top, 14)

                    Text("FOR").bxType(.label).foregroundStyle(Color.bxMuted).padding(.top, 20).padding(.leading, 4)
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(model.people) { person in
                                let on = event.forIDs.contains(person.id)
                                Button {
                                    if on { event.forIDs.removeAll { $0 == person.id } } else { event.forIDs.append(person.id) }
                                } label: {
                                    HStack(spacing: 6) {
                                        PersonAvatar(person: person, size: 20)
                                        Text(person.displayName)
                                    }
                                    .font(.geist(14, relativeTo: .subheadline))
                                    .foregroundStyle(Color.bxInk)
                                    .padding(.leading, 6).padding(.trailing, 12)
                                    .frame(minHeight: 34)
                                    .background(on ? Color.bxSurface : Color.bxDeep, in: Capsule())
                                    .overlay(Capsule().strokeBorder(on ? Color.bxInk : .clear, lineWidth: 1.5))
                                    .frame(minHeight: Spacing.tapTarget)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.top, 4)

                    EditorGroup {
                        EditorRow(icon: "car") {
                            Text("Drop-off and pickup")
                            Spacer()
                            Menu {
                                Button("No one") { event.driverID = nil }
                                ForEach(model.parents) { person in
                                    Button(person.displayName) { event.driverID = person.id }
                                }
                            } label: {
                                Text(model.person(event.driverID)?.displayName ?? "No one").foregroundStyle(Color.bxInk72)
                            }
                        }
                        EditorRow(icon: "bell", showsDivider: false) {
                            Text("Alert")
                            Spacer()
                            Menu {
                                ForEach(EventText.alertOptions, id: \.self) { option in
                                    Button(EventText.alertLabel(option)) { event.alertMinutes = option }
                                }
                            } label: {
                                Text(EventText.alertLabel(event.alertMinutes)).foregroundStyle(Color.bxInk72)
                            }
                        }
                    }
                    .padding(.top, 14)

                    EditorGroup {
                        TextField("Notes", text: $event.notes, axis: .vertical)
                            .lineLimit(3...8)
                            .tint(.bxAccent)
                            .font(.geist(16, relativeTo: .body))
                            .padding(.vertical, 14)
                            .padding(.horizontal, 14)
                    }
                    .padding(.top, 14)

                    if !showsTitle {
                        Button(action: save) {
                            Text("Add event")
                                .font(.geist(17, .medium, relativeTo: .body))
                                .foregroundStyle(Color.bxOnAccent)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Color.bxAccent.opacity(canSave ? 1 : 0.45), in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(!canSave)
                        .padding(.top, 22)
                    }
                    if !isNew {
                        Button { confirmsDelete = true } label: {
                            Text("Delete event")
                                .font(.geist(16, .medium, relativeTo: .body))
                                .foregroundStyle(Color.bxDueOverdue)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color.bxDueOverdueBg, in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .padding(.top, 24)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.bxBg)
        .onAppear { if isNew { titleFocused = true } }
        .confirmationDialog("Delete \(event.title.isEmpty ? "this event" : event.title)?", isPresented: $confirmsDelete,
                            titleVisibility: .visible) {
            Button("Delete event", role: .destructive) {
                CalendarStore.shared.delete(event.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Moving the start keeps the length of the event.
    private var startBinding: Binding<Date> {
        Binding {
            event.start
        } set: { newStart in
            let length = max(15 * 60, event.end.timeIntervalSince(event.start))
            if event.isAllDay {
                let day = Calendar.current.startOfDay(for: newStart)
                event.start = day
                event.end = day.addingTimeInterval(86_400)
            } else {
                event.start = newStart
                event.end = newStart.addingTimeInterval(length)
            }
        }
    }

    private func save() {
        guard canSave else { return }
        var saved = event
        saved.title = saved.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if saved.isAllDay {
            let day = Calendar.current.startOfDay(for: saved.start)
            saved.start = day
            saved.end = day.addingTimeInterval(86_400)
        }
        CalendarStore.shared.save(saved)
        dismiss()
    }
}

private struct EditorGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
            .bxPill(RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    }
}

private struct EditorRow<Content: View>: View {
    let icon: String
    var iconColor: Color? = nil
    var showsDivider = true
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(iconColor ?? Color.bxMuted)
                .frame(width: 20)
                .accessibilityHidden(true)
            content
                .font(.geist(16, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .overlay(alignment: .bottom) { if showsDivider { Hairline().padding(.leading, 46) } }
    }
}

// MARK: - New event draft

extension CalendarEvent {
    /// A new event on `day` at the next half hour (or 9 am on another day), one hour long, on the Family calendar.
    @MainActor
    static func draft(on day: Date = .now) -> CalendarEvent {
        let calendar = Calendar.current
        let store = CalendarStore.shared
        var start: Date
        if calendar.isDateInToday(day) {
            // Next half hour, on the dot.
            let now = Date.now
            let parts = calendar.dateComponents([.hour, .minute], from: now)
            let onHour = calendar.date(bySettingHour: parts.hour ?? 9, minute: 0, second: 0, of: now) ?? now
            start = onHour.addingTimeInterval((parts.minute ?? 0) < 30 ? 1800 : 3600)
        } else {
            start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        return CalendarEvent(id: UUID(), calendarID: store.writableCalendars.first?.id ?? UUID(), title: "",
                             start: start, end: start.addingTimeInterval(3600), isAllDay: false, location: "",
                             notes: "", forIDs: [], driverID: nil, alertMinutes: 30)
    }
}

// MARK: - Calendar access

/// Shown when the iPhone's calendars can't be read (access was declined).
struct CalendarAccessCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Calendar access is off")
                .font(.geist(16, .medium, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
            Text("Turn on Full Access to show your iPhone's calendars here, including Google or work calendars added in iOS Settings.")
                .font(.geist(14, relativeTo: .footnote))
                .foregroundStyle(Color.bxMuted)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Open Settings")
                    .font(.geist(15, .medium, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxOnAccent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 40)
                    .background(Color.bxAccent, in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bxSurface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .bxPill(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}
