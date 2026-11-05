import SwiftUI

@main
struct BexsonApp: App {
    @State private var model = BexsonApp.makeModel()
    @State private var router = BexsonApp.makeRouter()
    @AppStorage(AppearanceSetting.storageKey) private var appearance: AppearanceSetting = .system

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(router)
                .environment(\.avatarURLs, model.avatarURLs)
                .preferredColorScheme(appearance.colorScheme)
                .tint(.bxAccent)
                .task { await model.start() }
        }
    }

    private static func makeModel() -> AppModel {
        #if DEBUG
        // `-BexsonDemo YES`: sample family, no network (for Simulator screenshots).
        if UserDefaults.standard.bool(forKey: "BexsonDemo") {
            WeatherModel.shared.useSample()
            ChatModel.shared.items = ChatModel.preview().items
            ChatModel.shared.hasLoaded = true
            return .preview()
        }
        #endif
        return AppModel(client: SupabaseProvider.client)
    }

    private static func makeRouter() -> Router {
        let router = Router(route: initialRoute)
        #if DEBUG
        router.isSidebarOpen = UserDefaults.standard.string(forKey: "BexsonRoute") == "sidebar"
        #endif
        return router
    }

    private static var initialRoute: Route {
        #if DEBUG
        // `-BexsonRoute chat|questions|calendar|list|person|settings`
        switch UserDefaults.standard.string(forKey: "BexsonRoute") {
        case "chat": return .chat
        case "questions": return .questions
        case "calendar": return .calendar
        case "list": return .list(SampleData.familyList.id)
        case "person": return .person(SampleData.theo.id)
        case "settings": return .settings
        default: return .today
        }
        #else
        return .today
        #endif
    }
}
