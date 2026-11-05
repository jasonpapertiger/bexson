import SwiftUI

@main
struct BexsonApp: App {
    @State private var model = AppModel(client: SupabaseProvider.client)
    @State private var router = Router()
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
}
