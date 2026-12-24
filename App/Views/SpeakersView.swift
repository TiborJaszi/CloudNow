import SwiftUI

/// Play any single speaker, or all of them in turn.
struct SpeakersView: View {
    @Environment(SoundEngine.self) private var engine
    @State private var signal = Media.Signal.voice

    var body: some View {
        HStack(alignment: .top, spacing: 60) {
            SpeakerMap(active: engine.speaker) { speaker in
                if engine.speaker == speaker { engine.stop() } else { engine.play([speaker], signal: signal, repeats: true) }
            }
            .focusSection()

            VStack(alignment: .leading, spacing: 28) {
                Text(engine.speaker?.name ?? "Speaker check").font(.title2.bold())
                EngineLine(idle: "Pick a speaker, or play them in turn. The green ring marks the ceiling speakers, the ones only Atmos has.")
                    .font(.callout)
                    .frame(height: 190, alignment: .topLeading)
                Choice(values: Media.Signal.allCases, selection: $signal, title: \.title)
                VStack(spacing: 14) {
                    action("All in turn", "play.fill") { engine.play(Speaker.earLevel + Speaker.ceiling, signal: signal) }
                    action("Ceiling only", "arrow.up.to.line") { engine.play(Speaker.ceiling, signal: signal) }
                    action("Stop", "stop.fill") { engine.stop() }.disabled(!engine.isBusy)
                }
                .focusSection()
                OutputBadge()
            }
            .frame(width: 520, alignment: .leading)
        }
        .onChange(of: signal) { engine.stop() }
        .onPlayPauseCommand { engine.isBusy ? engine.stop() : engine.play(Speaker.earLevel + Speaker.ceiling, signal: signal) }
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(22)
        }
        .buttonStyle(PanelButton())
    }
}
