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
            TopBar(onBack: { router.back() }) {
                if let playing = NowPlayingModel.shared.current {
                    NowPlayingPill(playing: playing)
                        .transition(.opacity)
                }
            }
            .animation(Motion.dim, value: NowPlayingModel.shared.current)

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
        .task { await NowPlayingModel.shared.poll(api: model.api) }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 30
    @State private var isExpanded = false

    var body: some View {
        if let snapshot = weather.snapshot {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(Motion.sheet(reduceMotion: reduceMotion)) { isExpanded.toggle() }
                } label: {
                    currentRow(snapshot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isExpanded ? "Hides the forecast" : "Shows the forecast for 8:30 am and 3 pm")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

                if isExpanded {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 0) {
                        ForEach(snapshot.checkpoints) { point in
                            Hairline()   // outside a GridRow, so it spans the full width
                            CheckpointRow(point: point)
                        }
                        if snapshot.checkpoints.isEmpty {
                            Text("No hourly forecast right now")
                                .font(.geist(14, relativeTo: .footnote))
                                .foregroundStyle(Color.bxMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                        }
                    }
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .clipped()
        } else {
            placeholder
        }
    }

    private func currentRow(_ snapshot: WeatherModel.Snapshot) -> some View {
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
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.bxInk72)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .frame(width: 24, height: 24)
                            .background(Color.bxDeep, in: Circle())
                            .accessibilityHidden(true)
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
    let playing: BexsonAPI.NowPlaying

    @State private var pulse = false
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
                    .background {
                        Circle()
                            .stroke(Color.bxAccent.opacity(pulse ? 0 : 0.45), lineWidth: pulse ? 6 : 0)
                            .scaleEffect(pulse ? 1.8 : 1)
                    }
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
        .task(id: line) {
            guard !reduceMotion else { pulse = false; pan = false; return }
            withAnimation(.easeOut(duration: 2).repeatForever(autoreverses: false)) { pulse = true }
            pan = false
            try? await Task.sleep(for: .seconds(2))
            while !Task.isCancelled {
                let distance = max(0, textWidth - window + 12)
                guard distance > 0 else { try? await Task.sleep(for: .seconds(5)); continue }
                let seconds = Double(distance) / 18
                withAnimation(.easeInOut(duration: seconds)) { pan = true }
                try? await Task.sleep(for: .seconds(seconds + 2))
                withAnimation(.easeInOut(duration: seconds)) { pan = false }
                try? await Task.sleep(for: .seconds(seconds + 2))
            }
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
