import SwiftUI

/// Month title, this week's strip, and day sections. Events arrive in Phase 2
/// (Google Calendar and EventKit); until then each day shows a quiet empty state.
struct CalendarView: View {
    @Environment(Router.self) private var router
    @State private var selectedDay = Calendar.current.startOfDay(for: .now)

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onSidebar: { router.isSidebarOpen = true }) {
                // Phase 2: PlusButton(label: "New event") { … }
                EmptyView()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(selectedDay.formatted(.dateTime.month(.wide)))
                            .bxType(.greeting)
                            .foregroundStyle(Color.bxInk)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        DeepPill(minHeight: 36, horizontal: EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)) {
                            withAnimation(Motion.fill) { selectedDay = calendar.startOfDay(for: .now) }
                        } label: {
                            Text("Today").font(.geist(14, .medium, relativeTo: .subheadline))
                        }
                    }

                    WeekStrip(selectedDay: $selectedDay)
                        .padding(.horizontal, -6)
                        .padding(.top, 14)

                    ForEach(sectionDays, id: \.self) { day in
                        DaySection(day: day)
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
    }

    private var sectionDays: [Date] {
        (0..<3).compactMap { calendar.date(byAdding: .day, value: $0, to: selectedDay) }
    }
}

private struct WeekStrip: View {
    @Binding var selectedDay: Date
    private let calendar = Calendar.current

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDateInToday(day)
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isPast = day < calendar.startOfDay(for: .now)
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
                        Color.clear.frame(height: 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("This week")
    }

    private var days: [Date] {
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let start = calendar.date(byAdding: .day, value: -(weekday - calendar.firstWeekday + 7) % 7, to: today) ?? today
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}

private struct DaySection: View {
    let day: Date
    private let calendar = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: title, detail: detail)
            Text(calendar.isDateInToday(day) ? "Calendars connect in the next update" : "Nothing yet")
                .font(.geist(15, relativeTo: .subheadline))
                .foregroundStyle(Color.bxMuted)
                .padding(.top, 10)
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

#Preview("Calendar · Light") {
    PreviewHost { CalendarView() }
}

#Preview("Calendar · Dark") {
    PreviewHost(scheme: .dark) { CalendarView() }
}
