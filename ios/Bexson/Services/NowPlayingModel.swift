import Foundation
import Observation

/// "Now on WQXR" for Today. Refreshes about once a minute while Today is on screen.
@Observable
@MainActor
final class NowPlayingModel {
    static let shared = NowPlayingModel()

    var current: BexsonAPI.NowPlaying?
    private var isSample = false

    /// Polls while the calling view's task is alive.
    func poll(api: BexsonAPI?) async {
        guard !isSample else { return }
        while !Task.isCancelled {
            if let api {
                do { current = try await api.nowPlaying() } catch { current = nil }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// Debussy sample (DEBUG demo mode).
    func useSample() {
        isSample = true
        current = .init(station: "WQXR", title: "Clair de lune, from Suite bergamasque", composer: "Claude Debussy",
                        performer: "Seong-Jin Cho", playlistUrl: URL(string: "https://www.wqxr.org/playlist-daily/")!)
    }
}
