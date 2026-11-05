import SwiftUI

/// The app opens here: greeting card with weather and Bexson's questions,
/// today's calendar (Phase 2), and to-dos due today or overdue.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let weather: WeatherModel

    init(weather: WeatherModel = .shared) {
        self.weather = weather
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onSidebar: { router.isSidebarOpen = true }) {
                // Phase 5: "Now on WQXR" pill goes here (hidden until the backend source is ready).
                // NowPlayingPill(station: "WQXR")
                EmptyView()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GreetingCard(weather: weather)
                        .padding(.horizontal, -8)

                    SectionHeader(title: "Calendar")
                        .padding(.top, 26)
                    Text("Calendars connect in the next update")
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                        .padding(.top, 12)

                    todoSection
                        .padding(.top, 28)
                }
                .padding(.horizontal, Spacing.page)
                .padding(.top, 8)
                .padding(.bottom, 140)
            }
            .scrollIndicators(.hidden)
            .refreshable { await model.loadAll() }
        }
        .overlay(alignment: .bottom) { BottomFade().ignoresSafeArea(edges: .bottom) }
        .task { await weather.load() }
    }

    private var todoSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            let firstList = model.lists.first
            Button {
                if let firstList { router.go(.list(firstList.id)) }
            } label: {
                SectionHeader(title: "To\u{2011}dos", detail: firstList?.name ?? "", chevron: firstList != nil)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(firstList.map { "Opens \($0.name)" } ?? "")

            let due = model.dueNow
            if due.isEmpty {
                Text("Nothing due today")
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
                    .padding(.top, 12)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(due) { todo in
                        TodayTodoRow(todo: todo, emphasized: todo.id == due.first?.id)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

// MARK: - Greeting card

struct GreetingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let weather: WeatherModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(greeting)
                        .bxType(.greeting)
                        .foregroundStyle(Color.bxInk)
                        .accessibilityAddTraits(.isHeader)
                    Text(DateText.longDay(.now))
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxMuted)
                }

                WeatherRow(weather: weather)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
                    .overlay(alignment: .top) { Hairline() }
                    .padding(.top, 16)

                if !model.openQuestions.isEmpty {
                    Button { router.go(.questions) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(Color.bxAccent).frame(width: 6, height: 6).accessibilityHidden(true)
                            Text(questionsLine)
                                .font(.geist(15, relativeTo: .subheadline))
                                .foregroundStyle(Color.bxInk)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Chevron()
                        }
                        .frame(minHeight: Spacing.tapTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    .overlay(alignment: .top) { Hairline() }
                    .padding(.top, 14)
                }
            }
        }
    }

    private var greeting: String {
        let name = model.me?.displayName
        return [DateText.greeting(), name].compactMap { $0 }.joined(separator: ", ")
    }

    private var questionsLine: String {
        let count = model.openQuestions.count
        return count == 1 ? "1 question from Bexson" : "\(count) questions from Bexson"
    }
}

struct WeatherRow: View {
    let weather: WeatherModel
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 36

    var body: some View {
        if let snapshot = weather.snapshot {
            HStack(alignment: .center, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: snapshot.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: temperatureSize * 0.78))
                        .frame(height: temperatureSize)
                        .accessibilityLabel(snapshot.accessibilityCondition)
                    Text(snapshot.temperature)
                        .font(.geist(36, relativeTo: .largeTitle))
                        .tracking(-2.1)
                        .foregroundStyle(Color.bxInk)
                        .accessibilityLabel("\(snapshot.temperature) now")
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(snapshot.summary)
                        .font(.geist(15, relativeTo: .subheadline))
                        .foregroundStyle(Color.bxInk)
                    HStack(spacing: 10) {
                        Text("H \(snapshot.high)").accessibilityLabel("High \(snapshot.high)")
                        Text("L \(snapshot.low)").accessibilityLabel("Low \(snapshot.low)")
                        attributionMark
                    }
                    .font(.geistMono(12, relativeTo: .caption))
                    .foregroundStyle(Color.bxMuted)
                    .lineLimit(1)
                }
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "cloud.sun")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.bxMuted)
                    .accessibilityHidden(true)
                Text(weather.state == .unavailable ? "Weather is unavailable right now" : "Checking the weather…")
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
            }
            .frame(minHeight: 36)
        }
    }

    /// Apple Weather mark + legal link, as WeatherKit requires.
    @ViewBuilder
    private var attributionMark: some View {
        if let attribution = weather.attribution {
            Link(destination: attribution.legalPage) {
                AsyncImage(url: colorScheme == .dark ? attribution.markDark : attribution.markLight) { image in
                    image.resizable().scaledToFit()
                } placeholder: {
                    Text("Weather").underline()
                }
                .frame(height: 11)
            }
            .accessibilityLabel("Apple Weather, legal attribution")
        } else {
            Text("Weather").underline().accessibilityHidden(true)
        }
    }
}

// MARK: - To-do row (Today)

struct TodayTodoRow: View {
    @Environment(AppModel.self) private var model
    let todo: Todo
    var emphasized = false

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            CheckRing(isDone: todo.isDone, emphasized: true, title: todo.title) {
                withAnimation(Motion.fill) { model.toggleDone(todo) }
            }
            .padding(.leading, -11)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.title)
                    .font(.geist(17, emphasized ? .semibold : .regular, relativeTo: .body))
                    .foregroundStyle(Color.bxInk)
                TodoMetaLine(todo: todo, showsUnassigned: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let assignee = model.person(todo.assigneeID) {
                PersonAvatar(person: assignee, size: 24, ring: .bxBg)
                    .accessibilityLabel("Assigned to \(assignee.displayName)")
                    .accessibilityHidden(false)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Today · Light") {
    PreviewHost { TodayView(weather: .preview()) }
}

#Preview("Today · Dark") {
    PreviewHost(scheme: .dark) { TodayView(weather: .preview()) }
}
