import Foundation
import Observation
import SwiftUI

/// Screens reachable from the Home menu. There is no tab bar.
enum Route: Hashable, Sendable {
    case today
    case upcoming
    case calendar
    case chat
    case questions
    case list(UUID)
    case person(UUID)
    case settings
}

/// A page stack over the Home menu. Empty path = Home is showing.
/// Pages slide in from the right; Back slides them out and Home (or the
/// previous page) back in from the left.
enum EventSheet: Identifiable {
    case detail(UUID)
    case edit(CalendarEvent, isNew: Bool)

    var id: String {
        switch self {
        case .detail(let id): "detail-\(id)"
        case .edit(let event, let isNew): "edit-\(event.id)-\(isNew)"
        }
    }
}

@Observable
@MainActor
final class Router {
    private(set) var path: [Route]
    /// The page most recently on screen; Home highlights it.
    private(set) var lastVisited: Route
    /// Text to place in the Chat composer (from Home search).
    var chatDraft: String?
    /// While a to-do is open, its action pill replaces the Chat button.
    var isEditingTodo = false
    /// While rows are selected, the bulk action bar replaces the Chat button.
    var isSelecting = false
    /// Set by Home's + menu: the list page opens with a new to-do ready to type.
    var newTodoInList: UUID?
    /// Event detail or editor, shown as a sheet over any page.
    var eventSheet: EventSheet?
    /// Set from Today: the list page opens with this to-do's card open for editing.
    var openTodoID: UUID?

    init(path: [Route] = [.today]) {
        self.path = path
        self.lastVisited = path.last ?? .today
    }

    var isHome: Bool { path.isEmpty }

    /// The page on top, or the last one visited while Home is showing.
    var route: Route {
        get { path.last ?? lastVisited }
        set { path = [newValue]; lastVisited = newValue }
    }

    /// Pushes a page. If it's already in the stack, goes back to it instead.
    func go(_ route: Route) {
        guard path.last != route else { return }
        withAnimation(Motion.push) {
            if let index = path.firstIndex(of: route) {
                path = Array(path.prefix(through: index))
            } else {
                path.append(route)
            }
        }
        lastVisited = route
    }

    /// Pops one page (to Home when it's the last one).
    func back() {
        guard !path.isEmpty else { return }
        withAnimation(Motion.push) {
            let popped = path.removeLast()
            lastVisited = path.last ?? popped
        }
    }

    /// Back to Today with Home underneath (after a sign-in).
    func reset() {
        path = [.today]
        lastVisited = .today
        chatDraft = nil
        isEditingTodo = false
        newTodoInList = nil
        openTodoID = nil
    }

    func openChat(draft: String? = nil) {
        chatDraft = draft
        go(.chat)
    }
}
