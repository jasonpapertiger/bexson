import Foundation
import Observation

/// "Now on WQXR" for Today. Refreshes about once a minute while Today is on screen.
@Observable
@MainActor
final class NowPlayingModel {
    static let shared = NowPlayingModel()

    var current: BexsonAPI.NowPlaying?
    private var isSample = false
    private var lastFetch: Date?

    /// Polls about once a minute while the calling view's task is alive.
    func poll(api: BexsonAPI?) async {
        guard !isSample, let api else { return }
        while !Task.isCancelled {
            if let lastFetch, Date.now.timeIntervalSince(lastFetch) < 55 {
                try? await Task.sleep(for: .seconds(60 - Date.now.timeIntervalSince(lastFetch)))
                continue
            }
            do {
                let playing = try await api.nowPlaying()
                if playing != current { current = playing }
                lastFetch = .now
            } catch is CancellationError {
                return
            } catch {
                // Network blip: keep showing the last piece rather than flickering the pill.
                lastFetch = .now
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
