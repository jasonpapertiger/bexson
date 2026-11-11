import SwiftUI

/// The app opens here: greeting card with weather and Bexson's questions,
/// today's calendar (Phase 2), and to-dos due today or overdue.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.isPageActive) private var isActive
    @State private var newTodo: Todo?
    let weather: WeatherModel

    init(weather: WeatherModel = .shared) {
        self.weather = weather
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onBack: { router.back() }) {
                PlusButton(label: "New to-do") {
                    Task {
                        if let list = await model.defaultList() { newTodo = newDraft(in: list) }
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    GreetingCard(weather: weather)
                        .padding(.horizontal, -8)

                    TodayEvents()
                        .padding(.top, 26)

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
        // Now on WQXR sits at the lower left, across from the Chat button.
        .overlay(alignment: .bottomLeading) {
            if let playing = NowPlayingModel.shared.current {
                NowPlayingPill(playing: playing)
                    .padding(.leading, 16)
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .animation(Motion.dim, value: NowPlayingModel.shared.current)
        .sheet(item: $newTodo) { draft in
            NewTodoSheet(draft: draft)
                .presentationDetents([.height(300), .medium])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.bxBg)
        }
        // Only while Today is the page on screen and the app is open (covered pages stay mounted).
        .task(id: isActive) {
            guard isActive else { return }
            await weather.load()
        }
        .task(id: isActive) {
            guard isActive else { return }
            await NowPlayingModel.shared.poll(api: model.api)
        }
    }

    /// A new to-do in the first list, due today (the sheet lets you change both).
    private func newDraft(in list: TodoList) -> Todo {
        var draft = model.makeDraft(in: list.id)
        draft.dueDate = DayString.string(from: .now)
        return draft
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

// MARK: - Today's events

/// All-day first, then what's still ahead today (past events hidden). Four show; the rest fold under "View more".
private struct TodayEvents: View {
    @Environment(Router.self) private var router
    @State private var showsAll = false
    private let visibleCount = 4

    var body: some View {
        let now = Date.now
        let events = CalendarStore.shared.events(on: now).filter { $0.isAllDay || $0.end > now }
        let timedLeft = events.filter { !$0.isAllDay }.count
        let nextID = events.first { !$0.isAllDay }?.id
        VStack(alignment: .leading, spacing: 0) {
            Button { router.go(.upcoming) } label: {
                SectionHeader(title: "Calendar", detail: timedLeft == 0 ? "" : "\(timedLeft) left today", chevron: true)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Upcoming")

            if events.isEmpty {
                Text("Nothing else today")
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
                    .padding(.top, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(showsAll ? events : Array(events.prefix(visibleCount))) { event in
                        EventRow(event: event, isNext: event.id == nextID)
                    }
                    if events.count > visibleCount {
                        Button {
                            withAnimation(Motion.sheet) { showsAll.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .rotationEffect(.degrees(showsAll ? 180 : 0))
                                Text(showsAll ? "Show less" : "View \(events.count - visibleCount) more")
                            }
                            .font(.geist(14, relativeTo: .subheadline))
                            .foregroundStyle(Color.bxMuted)
                            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget, alignment: .leading)
                            .padding(.leading, 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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

            }
        }
    }

    private var greeting: String {
        let name = model.me?.displayName
        return [DateText.greeting(), name].compactMap { $0 }.joined(separator: ", ")
    }
}

struct WeatherRow: View {
    let weather: WeatherModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 30
    @State private var isExpanded = false

    var body: some View {
        if let snapshot = weather.snapshot {
            // Re-checks the clock every minute so passed times (and the 5 pm cutoff) drop off.
            TimelineView(.everyMinute) { context in
            let upcoming = weather.upcomingCheckpoints(now: context.date)
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(Motion.sheet(reduceMotion: reduceMotion)) { isExpanded.toggle() }
                } label: {
                    currentRow(snapshot, canExpand: !upcoming.isEmpty)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(upcoming.isEmpty)
                .accessibilityHint(upcoming.isEmpty ? "" : isExpanded ? "Hides the forecast" : "Shows the forecast for later today")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

                if isExpanded && !upcoming.isEmpty {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 0) {
                        ForEach(upcoming) { point in
                            CheckpointRow(point: point)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.bxGroup, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 12)
                    // Fades in place while the card grows; never slides over the row above.
                    .transition(.opacity)
                }
            }
            .clipped()
            }
        } else {
            placeholder
        }
    }

    private func currentRow(_ snapshot: WeatherModel.Snapshot, canExpand: Bool) -> some View {
            HStack(alignment: .center, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: snapshot.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: temperatureSize * 0.78))
                        .frame(height: temperatureSize)
                        .accessibilityLabel(snapshot.accessibilityCondition)
                    Text(snapshot.temperature)
                        .font(.geist(30, relativeTo: .largeTitle))
                        .tracking(-1.6)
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
                        Spacer(minLength: 0)
                        // Open/close control on the second line, so the summary keeps the full width.
                        // Hidden once nothing is left to show today (and after 5 pm).
                        if canExpand {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.bxInk72)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .frame(width: 24, height: 24)
                            .background(Color.bxDeep, in: Circle())
                            .accessibilityHidden(true)
                        }
                    }
                    .font(.geistMono(12, relativeTo: .caption))
                    .foregroundStyle(Color.bxMuted)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
    }

    private var placeholder: some View {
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

// MARK: - Weather checkpoint

/// "8:30 am · ☀ 46° · Sunny" row in the expanded weather.
private struct CheckpointRow: View {
    let point: WeatherModel.Checkpoint

    var body: some View {
        GridRow(alignment: .center) {
            Text(point.label)
                .font(.geistMono(13, relativeTo: .footnote))
                .foregroundStyle(Color.bxMuted)
                .frame(minHeight: 38)
            Image(systemName: point.symbolName)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 17))
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(point.temperature)
                .font(.geist(17, .medium, relativeTo: .body))
                .foregroundStyle(Color.bxInk)
            HStack {
                Text(point.condition)
                    .font(.geist(14, relativeTo: .footnote))
                    .foregroundStyle(Color.bxMuted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let chance = point.precipitationChance {
                    Text("\(chance)%")
                        .font(.geistMono(12, relativeTo: .caption))
                        .foregroundStyle(Color.bxMuted)
                        .accessibilityLabel("\(chance) percent chance of rain")
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Now on WQXR

/// Top-bar pill: pulsing dot, "NOW ON WQXR", and the piece panning slowly. Opens the playlist.
struct NowPlayingPill: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPageActive) private var isActive
    let playing: BexsonAPI.NowPlaying

    @State private var pan = false
    @State private var textWidth: CGFloat = 0
    private let window: CGFloat = 128

    private var line: String {
        let composer = playing.composer.split(separator: " ").last.map(String.init) ?? playing.composer
        return [composer, playing.title, playing.performer].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Button { openURL(playing.playlistUrl) } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.bxAccent)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text("NOW ON WQXR")
                        .font(.geistMono(10, relativeTo: .caption2))
                        .tracking(0.8)
                        .foregroundStyle(Color.bxMuted)
                    Text(line)
                        .font(.geist(13, relativeTo: .footnote))
                        .foregroundStyle(Color.bxInk)
                        .lineLimit(1)
                        .fixedSize()
                        .background(GeometryReader { geo in
                            Color.clear.onAppear { textWidth = geo.size.width }
                                .onChange(of: line) { _, _ in textWidth = geo.size.width }
                        })
                        .offset(x: pan ? -max(0, textWidth - window + 12) : 0)
                        .frame(width: window, alignment: .leading)
                        .clipped()
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.9), .init(color: .clear, location: 1),
                        ], startPoint: .leading, endPoint: .trailing))
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 14)
            .frame(minHeight: Spacing.tapTarget)
            .background(Color.bxSurface, in: Capsule())
            .bxPill(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now on WQXR: \(playing.composer), \(playing.title)\(playing.performer.map { ", \($0)" } ?? "")")
        .accessibilityHint("Opens the WQXR playlist")
        .accessibilityAddTraits(.isLink)
        // Pans the title across once per piece, then rests at the start (no endless animation).
        .task(id: "\(line)|\(isActive)") {
            pan = false
            guard isActive, !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(2))
            for _ in 0..<1 {
                let distance = max(0, textWidth - window + 12)
                guard distance > 0, !Task.isCancelled else { return }
                let seconds = Double(distance) / 18
                withAnimation(.easeInOut(duration: seconds)) { pan = true }
                try? await Task.sleep(for: .seconds(seconds + 2))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: seconds)) { pan = false }
                try? await Task.sleep(for: .seconds(seconds + 3))
            }
        }
    }
}

// MARK: - To-do row (Today)

struct TodayTodoRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    let todo: Todo
    var emphasized = false

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            CheckRing(isDone: todo.isDone, emphasized: true, title: todo.title) {
                withAnimation(Motion.fill) { model.toggleDone(todo) }
            }
            .padding(.leading, -11)
            // Tapping the to-do opens it for editing in its list.
            Button {
                router.openTodoID = todo.id
                router.go(.list(todo.listID))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(todo.title)
                        .font(.geist(17, emphasized ? .semibold : .regular, relativeTo: .body))
                        .foregroundStyle(Color.bxInk)
                        .multilineTextAlignment(.leading)
                    TodoMetaLine(todo: todo, showsUnassigned: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the to-do to edit")
            AssigneeAvatarMenu(todo: todo, size: 24, ring: .bxBg)
        }
        .padding(.vertical, 4)
    }
}

#Preview("Today · Light") {
    PreviewHost { TodayView(weather: .preview()) }
}

#Preview("Today · Dark") {
    PreviewHost(scheme: .dark) { TodayView(weather: .preview()) }
}
