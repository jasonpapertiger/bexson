import SwiftUI

/// Signed-out → sign in; signed-in → the main shell.
struct RootView: View {
    @Environment(AppModel.self) private var model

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
    }
}

/// The app shell: current screen, floating Chat button, sidebar drawer.
struct MainShell: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .bottomTrailing) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color.bxBg.ignoresSafeArea())

            if showsChatButton {
                ChatButton { router.openChat() }
                    .padding(.trailing, 16)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }

            // Edge swipe opens the sidebar.
            Color.clear
                .frame(width: 16)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.width > 40 { openSidebar() }
                })
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
        }
        .overlay { sidebarLayer }
        .overlay(alignment: .top) { ErrorBanner() }
        .animation(Motion.dim, value: showsChatButton)
    }

    @ViewBuilder
    private var screen: some View {
        switch router.route {
        case .today: TodayView()
        case .calendar: CalendarView()
        case .chat: ChatView(mode: .thread)
        case .questions: ChatView(mode: .questions)
        case .list(let id): ToDosView(listID: id)
        case .person(let id): PersonView(personID: id)
        case .settings: SettingsView()
        }
    }

    private var showsChatButton: Bool {
        switch router.route {
        case .chat, .questions: false
        case .list: !router.isEditingTodo
        default: true
        }
    }

    @ViewBuilder
    private var sidebarLayer: some View {
        ZStack(alignment: .leading) {
            if router.isSidebarOpen {
                Color.bxScrim
                    .ignoresSafeArea()
                    .onTapGesture { closeSidebar() }
                    .accessibilityLabel("Close sidebar")
                    .accessibilityAddTraits(.isButton)
                    .transition(.opacity)

                SidebarView()
                    .frame(width: Spacing.sidebarWidth)
                    .frame(maxHeight: .infinity)
                    .background(Color.bxBg.ignoresSafeArea())
                    .shadow(color: Color.black.opacity(0.12), radius: 16, x: 12)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
                    .gesture(DragGesture(minimumDistance: 16).onEnded { value in
                        if value.translation.width < -60 { closeSidebar() }
                    })
            }
        }
        .animation(Motion.sheet(reduceMotion: reduceMotion), value: router.isSidebarOpen)
    }

    private func openSidebar() { router.isSidebarOpen = true }
    private func closeSidebar() { router.isSidebarOpen = false }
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
