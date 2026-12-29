import AVFoundation
import AVKit
import MediaPlayer
import Observation
import UIKit

/// Shows picture reels for calibrating the light behind the TV. A server at home says which one, and is told
/// several times a second where the reel is, so that it knows which picture the TV's camera is looking at.
@MainActor @Observable final class LightLink {
    enum State: Equatable {
        case searching, ready, playing, failed(String)
    }

    private struct Report: Encodable {
        let run: Int
        let state: String
        let seconds: Double
        let headroom: Double
    }

    private struct Order: Decodable {
        let run: Int
        let reel: String?
        /// A calibration is going on: no screen saver, also between two reels.
        let awake: Bool?
    }

    private(set) var state = State.searching
    let player = AVPlayer()
    @ObservationIgnored private var run = 0
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    /// The server's address isn't in the source: `tools/deploy.py` puts it into the app.
    static let server: URL? = Bundle.main.url(forResource: "light-server", withExtension: "txt", subdirectory: "Media")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var isPlaying: Bool { state == .playing }

    init() {
        player.isMuted = true
        player.actionAtItemEnd = .pause
    }

    /// Runs as long as the app is on screen.
    func listen() async {
        guard let server = Self.server else { return }
        while !Task.isCancelled {
            do {
                follow(try await report(to: server), on: server)
            } catch {
                if !isPlaying, !Task.isCancelled { state = .searching }
            }
            try? await Task.sleep(for: .milliseconds(isPlaying ? 200 : 1500))
        }
        stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// The run stays the same, so the server's order doesn't start it again.
    func stop() {
        player.replaceCurrentItem(with: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        Self.screenMode?.preferredDisplayCriteria = nil
        if isPlaying { state = .ready }
    }

    private func follow(_ order: Order, on server: URL) {
        UIApplication.shared.isIdleTimerDisabled = order.awake == true || isPlaying
        if case .failed = state, order.run == run { return }
        if state == .searching { state = .ready }
        guard order.run != run else { return }
        run = order.run
        guard let reel = order.reel, let url = URL(string: reel, relativeTo: server) else { return stop() }
        let item = AVPlayerItem(url: url.absoluteURL)
        player.replaceCurrentItem(with: item)
        player.play()
        Task { await matchScreen(to: item.asset) }
        UIApplication.shared.isIdleTimerDisabled = true
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "TV light calibration",
                                                           MPNowPlayingInfoPropertyPlaybackRate: 1.0]
        MPNowPlayingInfoCenter.default().playbackState = .playing
        state = .playing
    }

    private static var screenMode: AVDisplayManager? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first?.avDisplayManager
    }

    /// Asks the TV for SDR or HDR as the reel has it: a bare player layer doesn't do that by itself.
    /// Works only with "Match Content" on in the Apple TV's settings.
    private func matchScreen(to asset: AVAsset) async {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let format = try? await track.load(.formatDescriptions).first,
              let rate = try? await track.load(.nominalFrameRate), isPlaying else { return }
        Self.screenMode?.preferredDisplayCriteria = AVDisplayCriteria(refreshRate: rate, formatDescription: format)
    }

    private func report(to server: URL) async throws -> Order {
        if isPlaying, player.currentItem?.status == .failed {
            let reason = player.currentItem?.error?.localizedDescription ?? "The reel doesn't play."
            stop()
            state = .failed(reason)
        }
        var request = URLRequest(url: server.appending(path: "api/reel/app"), timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Report(run: run, state: word, seconds: seconds, headroom: headroom))
        let (data, _) = try await session.data(for: request)
        return try JSONDecoder().decode(Order.self, from: data)
    }

    private var seconds: Double {
        let time = player.currentTime().seconds
        return time.isFinite ? time : 0
    }

    /// How much brighter than SDR white this screen may get at the moment.
    private var headroom: Double {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        return Double(screen?.currentEDRHeadroom ?? 1)
    }

    private var word: String {
        switch state {
        case .searching, .ready: "ready"
        case .failed(let reason): "failed: \(reason)"
        case .playing: player.timeControlStatus == .playing ? "playing" : "waiting"
        }
    }
}
