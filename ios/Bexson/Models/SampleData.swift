import Foundation
import SwiftUI

/// Sample family for previews (matches the approved mockups).
enum SampleData {
    static let household = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!
    static let jasonUser = UUID(uuidString: "00000000-0000-0000-0000-0000000000F1")!

    static let jason = Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, householdID: household,
                              kind: "parent", displayName: "Jason", email: "jason@example.com", authUserID: jasonUser,
                              birthdate: "1984-03-12", likes: ["Coffee", "Long walks"], dislikes: ["Cilantro"],
                              notes: "", avatarPath: nil, colorKey: 0, sort: 0)
    static let sam = Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, householdID: household,
                            kind: "parent", displayName: "Sam", email: "sam@example.com", authUserID: nil,
                            birthdate: "1986-07-02", likes: ["Gardening"], dislikes: [], notes: "",
                            avatarPath: nil, colorKey: 1, sort: 1)
    static let theo = Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, householdID: household,
                             kind: "child", displayName: "Theo", email: nil, authUserID: nil,
                             birthdate: day(offsetYears: -9, days: -40), likes: ["Soccer", "Dinosaurs", "Mac and cheese"],
                             dislikes: ["Mushrooms"], notes: "Team wears blue this season.", avatarPath: nil, colorKey: 2, sort: 2)
    static let wren = Person(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, householdID: household,
                             kind: "child", displayName: "Wren", email: nil, authUserID: nil,
                             birthdate: day(offsetYears: -6, days: -100), likes: ["Swimming", "Drawing"],
                             dislikes: ["Loud noises"], notes: "", avatarPath: nil, colorKey: 3, sort: 3)

    static let people = [jason, sam, theo, wren]

    static let familyList = TodoList(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1")!, householdID: household,
                                     name: "Family", color: ListColor.teal.rawValue, shape: "circle",
                                     visibility: "shared", ownerID: jasonUser, sort: 0)
    static let lists = [
        familyList,
        TodoList(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!, householdID: household, name: "Groceries",
                 color: ListColor.orange.rawValue, shape: "diamond", visibility: "shared", ownerID: jasonUser, sort: 1),
        TodoList(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B3")!, householdID: household, name: "School",
                 color: ListColor.blue.rawValue, shape: "triangle", visibility: "shared", ownerID: jasonUser, sort: 2),
        TodoList(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B4")!, householdID: household, name: "House",
                 color: ListColor.pink.rawValue, shape: "square", visibility: "private", ownerID: jasonUser, sort: 3),
    ]

    static var todos: [Todo] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func d(_ offset: Int) -> String { DayString.string(from: cal.date(byAdding: .day, value: offset, to: today)!) }
        func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: today)!)!
        }
        func todo(_ n: Int, _ title: String, due: String?, remind: Date? = nil, assignee: Person?, about: [Person] = [],
                  notes: String = "", done: Date? = nil, list: TodoList = familyList) -> Todo {
            Todo(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-0000000001%02d", n))!, listID: list.id,
                 householdID: household, title: title, notes: notes, dueDate: due, remindAt: remind,
                 assigneeID: assignee?.id, aboutIDs: about.map(\.id), doneAt: done, doneBy: done == nil ? nil : jasonUser,
                 sort: n, createdAt: .now)
        }
        return [
            todo(1, "Book Wren's checkup", due: d(-1), remind: at(-1, 10), assignee: jason, about: [wren], notes: "Call by 10 am"),
            todo(2, "Sign the field trip form", due: d(0), remind: at(0, 19, 30), assignee: sam, about: [theo]),
            todo(3, "Renew car registration", due: d(8), assignee: nil),
            todo(4, "Birthday gift for Nana", due: d(16), remind: at(16, 9), assignee: jason, about: [theo, wren],
                 notes: "She mentioned wanting a new garden kneeler."),
            todo(5, "Pick up dry cleaning", due: nil, assignee: sam),
            todo(6, "Pay the water bill", due: d(0), assignee: sam, done: at(0, 8, 2)),
            todo(7, "Milk", due: nil, assignee: nil, list: lists[1]),
            todo(8, "Library books back", due: d(2), assignee: nil, about: [theo], list: lists[2]),
        ]
    }

    static let questions: [MemoryQuestion] = [
        MemoryQuestion(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C1")!, kind: "conflict",
                       prompt: "Theo's soccer practice is on Wednesdays at 3:30, but an older note says Tuesdays at 4.",
                       options: [.init(id: "f1", label: "Wednesdays 3:30"), .init(id: "f2", label: "Tuesdays 4")],
                       payload: ["source": .string("From today's calendar · Note from Sam, Sep 2")]),
        MemoryQuestion(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C2")!, kind: "sensitive_confirm",
                       prompt: "Jason has physical therapy on Monday mornings at 7. This looks personal, so I haven't saved it yet.",
                       options: [.init(id: "private", label: "Save for me only"), .init(id: "shared", label: "Share"), .init(id: "skip", label: "Don't save")],
                       payload: ["source": .string("From Chat · Today 9:12 am")]),
    ]

    static let facts: [MemoryFact] = [
        MemoryFact(id: UUID(), householdID: household, rootID: nil, statement: "Theo's soccer team wears blue this season.",
                   status: "current", visibility: "shared", sourceID: nil, sensitive: false,
                   createdAt: Calendar.current.date(byAdding: .day, value: -21, to: .now),
                   source: MemorySource(kind: "typed", title: "Note from Sam", createdAt: Calendar.current.date(byAdding: .day, value: -21, to: .now))),
        MemoryFact(id: UUID(), householdID: household, rootID: nil, statement: "Theo has a field trip on Friday.",
                   status: "current", visibility: "shared", sourceID: nil, sensitive: false, createdAt: .now,
                   source: MemorySource(kind: "chat", title: nil, createdAt: .now)),
        MemoryFact(id: UUID(), householdID: household, rootID: nil, statement: "Theo doesn't like mushrooms.",
                   status: "current", visibility: "shared", sourceID: nil, sensitive: false,
                   createdAt: Calendar.current.date(byAdding: .day, value: -60, to: .now),
                   source: MemorySource(kind: "chat", title: nil, createdAt: Calendar.current.date(byAdding: .day, value: -60, to: .now))),
    ]

    private static func day(offsetYears: Int, days: Int) -> String {
        let cal = Calendar.current
        let date = cal.date(byAdding: .day, value: days, to: cal.date(byAdding: .year, value: offsetYears, to: .now)!)!
        return DayString.string(from: date)
    }
}

extension AppModel {
    /// A model filled with sample data and no network (for previews).
    static func preview() -> AppModel {
        let model = AppModel(client: nil)
        model.userID = SampleData.jasonUser
        model.householdID = SampleData.household
        model.people = SampleData.people
        model.lists = SampleData.lists
        model.todos = SampleData.todos
        model.questions = SampleData.questions
        return model
    }
}

/// Wraps a screen with sample environment objects, in light or dark.
struct PreviewHost<Content: View>: View {
    var scheme: ColorScheme = .light
    var route: Route = .today
    @ViewBuilder var content: Content
    @State private var model = AppModel.preview()
    @State private var router = Router()

    var body: some View {
        content
            .environment(model)
            .environment(router)
            .environment(\.avatarURLs, model.avatarURLs)
            .background(Color.bxBg)
            .preferredColorScheme(scheme)
            .onAppear { router.route = route }
    }
}
