import AVFoundation
import SwiftUI

/// Says whether the calibration server is there; the reels themselves start from the server and cover everything.
struct LightView: View {
    @Environment(LightLink.self) private var link

    private var line: (icon: String, title: String, detail: String) {
        switch link.state {
        case .searching: ("wifi.exclamationmark", "Looking for the server", "The calibration service at home doesn't answer yet.")
        case .ready: ("checkmark.circle", "Ready", "Pictures start by themselves when a calibration begins.")
        case .playing: ("play.circle", "Calibrating", "Press Back to stop.")
        case .failed(let reason): ("xmark.circle", "The pictures don't play", reason)
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: line.icon).font(.system(size: 90)).foregroundStyle(Theme.sage)
            Text(line.title).font(.title2)
            Text(line.detail).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusable()
    }
}

/// The reel, edge to edge with nothing on top.
struct ReelView: View {
    @Environment(LightLink.self) private var link

    var body: some View {
        ReelSurface(player: link.player)
            .ignoresSafeArea()
            .background(Color.black.ignoresSafeArea())
            .focusable()
            .focusEffectDisabled()
            .onExitCommand { link.stop() }
    }
}

private struct ReelSurface: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .black
        if let layer = view.layer as? AVPlayerLayer {
            layer.player = player
            layer.videoGravity = .resize
        }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}
