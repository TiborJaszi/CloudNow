import AVFoundation
import SwiftUI

/// Plays one format full screen, then asks how it went.
///
/// During passthrough nothing on screen can take focus: tvOS mixes its navigation clicks into the stream,
/// which the soundbar would play as static.
struct PlayView: View {
    let test: SoundTest
    let decoder: Decoder

    @Environment(SoundEngine.self) private var engine
    @Environment(Results.self) private var results
    @Environment(\.dismiss) private var dismiss
    @State private var stage: Stage

    private enum Stage { case warning, playing, question }

    init(test: SoundTest, decoder: Decoder) {
        self.test = test
        self.decoder = decoder
        _stage = State(initialValue: decoder == .soundbar ? .warning : .playing)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch stage {
            case .warning: warning
            case .playing: playing
            case .question: question
            }
        }
        .onAppear { if stage == .playing { start() } }
        .onDisappear { engine.release() }
        .onChange(of: engine.state) {
            switch engine.state {
            case .finished, .failed: stage = .question
            default: break
            }
        }
    }

    private var warning: some View {
        VStack(spacing: 34) {
            Text(test.name).font(.title2.bold())
            Label("Turn the volume down first", systemImage: "speaker.wave.1.fill").font(.title3).foregroundStyle(Theme.terracotta)
            Text("If the soundbar doesn't recognise the raw stream, you hear loud static. Press Back to stop it at any time.\n\nIn Settings › Video and Audio, turn off Navigation Clicks and Continuous Audio Connection: both break passthrough.")
                .multilineTextAlignment(.center).frame(maxWidth: 1100).foregroundStyle(.secondary)
            Button { stage = .playing; start() } label: { Text("Play").font(.headline).padding(.horizontal, 70).padding(.vertical, 20) }
                .buttonStyle(PanelButton(radius: 40))
        }
    }

    private var playing: some View {
        ZStack(alignment: .bottom) {
            if decoder == .appleTV, test.hasVideo {
                PlayerSurface(player: engine.player).ignoresSafeArea()
            } else {
                Image(systemName: "waveform").font(.system(size: 220)).foregroundStyle(Theme.sage)
                    .symbolEffect(.variableColor.iterative, isActive: engine.state == .playing)
                    .frame(maxHeight: .infinity)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(test.name).font(.headline)
                    Text("Look at the soundbar: it should show \(test.shows(decoder)).").font(.callout)
                    if case .preparing(let what) = engine.state { Text(what).font(.caption).foregroundStyle(Theme.sand) }
                    if engine.bitstreamClockOK == false {
                        Text("The output is not on the HDMI clock, so expect static.").font(.caption).foregroundStyle(Theme.terracotta)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    if decoder == .soundbar {
                        Text("Raw bitstream, \(engine.output.channels) ch link, \(Int(engine.output.sampleRate / 1000)) kHz").font(.caption)
                    } else {
                        OutputBadge()
                    }
                    Text("Back: stop").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(36)
            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 28))
        }
        .focusable()
        .onExitCommand { engine.stop(); stage = .question }
        .onPlayPauseCommand { engine.stop(); stage = .question }
    }

    private var question: some View {
        VStack(spacing: 30) {
            if case .failed(let why) = engine.state {
                Label("It didn't play", systemImage: "exclamationmark.triangle.fill").font(.title2.bold()).foregroundStyle(Theme.terracotta)
                Text(why).multilineTextAlignment(.center).frame(maxWidth: 1100)
                answer("Close", "xmark") { dismiss() }
            } else {
                Text("Did it play correctly?").font(.title2.bold())
                Text("Expected on the soundbar: \(test.shows(decoder))").foregroundStyle(.secondary)
                ForEach(Results.Mark.allCases) { mark in
                    answer(mark.title, mark.icon) { results[Results.id(test, decoder)] = mark; dismiss() }
                }
                answer("Play again", "arrow.clockwise") { stage = .playing; start() }
            }
        }
        .onExitCommand { dismiss() }
    }

    private func answer(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon).font(.headline).frame(width: 560, alignment: .leading).padding(22)
        }
        .buttonStyle(PanelButton())
    }

    private func start() {
        switch decoder {
        case .soundbar: if let stream = test.bitstream { engine.playBitstream(stream) }
        case .appleTV: if let source = test.system, let url = source.url { engine.play(url, ownAtmos: source.isOwnAtmos) }
        }
    }
}

private extension SoundTest.Source {
    var isOwnAtmos: Bool { if case .ownAtmos = self { true } else { false } }
}

/// The picture of a test clip.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        (view.layer as? AVPlayerLayer)?.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}
