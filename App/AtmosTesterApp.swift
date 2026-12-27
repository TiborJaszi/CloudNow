import SwiftUI

@main struct AtmosTesterApp: App {
    @State private var engine = SoundEngine()
    @State private var results = Results()
    @State private var light = LightLink()
    @State private var screen = Screen.launch
    @Environment(\.scenePhase) private var phase

    enum Screen: String {
        case test, speakers, movement, formats, light, status

        static var launch: Screen { LaunchOption.screen.flatMap(Screen.init) ?? .test }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $screen) {
                Tab("Full test", systemImage: "checklist", value: Screen.test) { FullTestView() }
                Tab("Speakers", systemImage: "hifispeaker.2", value: Screen.speakers) { SpeakersView() }
                Tab("Movement", systemImage: "move.3d", value: Screen.movement) { MovementView() }
                Tab("Formats", systemImage: "waveform", value: Screen.formats) { FormatsView() }
                if LightLink.server != nil {
                    Tab("TV light", systemImage: "light.panel", value: Screen.light) { LightView() }
                }
                Tab("Status", systemImage: "info.circle", value: Screen.status) { StatusView() }
            }
            .background(Theme.background.ignoresSafeArea())
            .tint(Theme.sage)
            .overlay { if light.isPlaying { ReelView() } }
            .task(id: phase) { if phase == .active { await light.listen() } }
            .environment(light)
            .environment(engine)
            .environment(results)
            .onChange(of: screen) { engine.release() }
            .onChange(of: phase) { if phase == .background { engine.release() } }
        }
    }
}
