import SwiftUI

/// Signed-out → sign in; signed-in → the main shell.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        ZStack {
            Color.bxBg.ignoresSafeArea()
            switch model.authState {
            case .loading:
                BexsonMark(size: 36)
                    .accessibilityLabel("Loading")
            case .signedOut, .notAllowed:
                SignInView()
            case .signedIn:
                MainShell()
            }
        }
        // Each sign-in starts fresh on Today (never on the last person's page).
        .onChange(of: model.sessionID) { _, _ in router.reset() }
    }
}

/// The app shell: the Home menu with a stack of pages over it, plus the floating Chat button.
/// Pages slide in from the right; Back (or a swipe from the left edge) slides them away,
/// and the page underneath comes back in from the left.
struct MainShell: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    /// How far a covered page shifts left (iOS-style parallax).
    private let coveredShift: CGFloat = -0.28

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .bottomTrailing) {
                SidebarView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color.bxBg.ignoresSafeArea())
                    .offset(x: shift(covered: !router.isHome, width: width))
                    .allowsHitTesting(router.isHome)
                    .accessibilityHidden(!router.isHome)
                    .environment(\.isPageActive, router.isHome && scenePhase == .active)

                ForEach(entries) { entry in
                    let isTop = entry.index == router.path.count - 1
                    screen(entry.route)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(Color.bxBg.ignoresSafeArea())
                        .shadow(color: Color.black.opacity(isTop ? 0.08 : 0), radius: 12, x: -4)
                        .offset(x: shift(covered: !isTop, width: width))
                        .allowsHitTesting(isTop)
                        .accessibilityHidden(!isTop)
                        .environment(\.isPageActive, isTop && scenePhase == .active)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                        .zIndex(Double(entry.index + 1))
                }

                if showsChatButton {
                    ChatButton(badge: model.openQuestions.count) {
                        // Questions waiting? Open them; otherwise the chat.
                        if model.openQuestions.isEmpty { router.openChat() } else { router.go(.questions) }
                    }
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        // Stays at the bottom instead of riding up on the keyboard.
                        .ignoresSafeArea(.keyboard)
                        .transition(.opacity)
                        .zIndex(1000)
                }

            }
            // Swipe from the left edge goes back. A simultaneous gesture (not an overlay strip),
            // so taps near the left edge still reach checkboxes and the Back button.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { value in
                guard !router.isHome, value.startLocation.x < 24,
                      value.translation.width > 60, abs(value.translation.height) < 80 else { return }
                router.back()
            })
        }
        .overlay(alignment: .top) { ErrorBanner() }
        .animation(Motion.dim, value: showsChatButton)
        .sheet(item: eventSheetBinding) { sheet in
            switch sheet {
            case .detail(let id):
                EventDetailSheet(eventID: id)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Color.bxSurface)
            case .edit(let event, let isNew):
                EventEditorSheet(event: event, isNew: isNew)
                    .presentationDetents([.large])
                    .presentationBackground(Color.bxBg)
            }
        }
        // The calendar integration (sample data until Phase 2) loads once the family is known.
        // Back from iOS Settings (maybe after turning on calendar access): check again.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, CalendarStore.shared.source == .device else { return }
            Task { await CalendarStore.shared.requestAccessAndLoad() }
        }
        .onChange(of: CalendarStore.shared.lastError) { _, message in
            guard let message else { return }
            model.errorMessage = message
            CalendarStore.shared.lastError = nil
        }
        .task(id: model.people.count) {
            await CalendarStore.shared.prepare(people: model.people, me: model.me, ephemeral: model.client == nil)
        }
    }

    private struct Entry: Identifiable {
        let index: Int
        let route: Route
        var id: String { "\(index)-\(route)" }
    }

    private var entries: [Entry] {
        router.path.enumerated().map { Entry(index: $0.offset, route: $0.element) }
    }

    private func shift(covered: Bool, width: CGFloat) -> CGFloat {
        covered && !reduceMotion ? width * coveredShift : 0
    }

    @ViewBuilder
    private func screen(_ route: Route) -> some View {
        switch route {
        case .today: TodayView()
        case .calendar: UpcomingView()
        case .chat: ChatView(mode: .thread)
        case .questions: ChatView(mode: .questions)
        case .list(let id): ToDosView(listID: id)
        case .person(let id): PersonView(personID: id)
        case .settings: SettingsView()
        case .upcoming: UpcomingView()
        }
    }

    private var eventSheetBinding: Binding<EventSheet?> {
        Binding { router.eventSheet } set: { router.eventSheet = $0 }
    }

    private var showsChatButton: Bool {
        if router.isHome { return true }
        if router.isSelecting { return false }
        switch router.route {
        case .chat, .questions: return false
        case .list: return !router.isEditingTodo
        default: return true
        }
    }
}

/// Quiet one-line error at the top that clears itself.
struct ErrorBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(.geist(14, relativeTo: .footnote))
                .foregroundStyle(Color.bxDueOverdue)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.bxDueOverdueBg, in: Capsule())
                .padding(.top, 4)
                .padding(.horizontal, 24)
                .transition(.opacity)
                .accessibilityAddTraits(.isStaticText)
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(4))
                    if model.errorMessage == message { model.errorMessage = nil }
                }
                .onTapGesture { model.errorMessage = nil }
        }
    }
}

#Preview("Shell · Light") {
    PreviewHost { MainShell() }
}

#Preview("Shell · Dark") {
    PreviewHost(scheme: .dark) { MainShell() }
}
