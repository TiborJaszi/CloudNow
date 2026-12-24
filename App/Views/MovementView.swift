import SwiftUI

/// Sounds that travel through the room while a dot shows where they should be.
struct MovementView: View {
    @Environment(SoundEngine.self) private var engine
    @State private var current: Media.Move?

    private var playing: Media.Move? { engine.isBusy ? current : nil }

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            VStack(alignment: .leading, spacing: 20) {
                RoomBackdrop(sound: engine.state == .playing ? current?.position(at: engine.time) : nil)
                Text(playing?.listen ?? "Pick a sound. The dot shows where you should hear it.").font(.callout)
                EngineLine().font(.caption)
            }
            VStack(spacing: 14) {
                ForEach(Media.info.moves) { move in
                    Button { toggle(move) } label: {
                        Label(move.title, systemImage: playing?.id == move.id ? "stop.fill" : "play.fill")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(22)
                    }
                    .buttonStyle(PanelButton(selected: playing?.id == move.id))
                }
                OutputBadge().padding(.top, 20)
            }
            .frame(width: 520)
            .focusSection()
        }
        .onPlayPauseCommand { engine.stop() }
        .onAppear { Media.info.moves.first { $0.id == LaunchOption.play }.map(toggle) }
    }

    private func toggle(_ move: Media.Move) {
        guard playing?.id != move.id, let url = Media.url(move.file) else { return engine.stop() }
        current = move
        engine.play(url, ownAtmos: true, loops: true)
    }
}
