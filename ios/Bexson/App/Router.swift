import Foundation
import Observation

/// Screens reachable from the sidebar. There is no tab bar.
enum Route: Hashable, Sendable {
    case today
    case calendar
    case chat
    case questions
    case list(UUID)
    case person(UUID)
    case settings
}

@Observable
@MainActor
final class Router {
    var route: Route
    var isSidebarOpen = false
    /// Text to place in the Chat composer (from sidebar search).
    var chatDraft: String?
    /// While a to-do is open, its action pill replaces the Chat button.
    var isEditingTodo = false

    init(route: Route = .today) {
        self.route = route
    }

    func go(_ route: Route) {
        self.route = route
        isSidebarOpen = false
    }

    func openChat(draft: String? = nil) {
        chatDraft = draft
        go(.chat)
    }
}
