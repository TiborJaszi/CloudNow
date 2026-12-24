import SwiftUI

@main struct AtmosTesterApp: App {
    @State private var engine = SoundEngine()
    @State private var results = Results()
    @State private var screen = Screen.launch
    @Environment(\.scenePhase) private var phase

    enum Screen: String {
        case test, speakers, movement, formats, status

        /// `-screen formats` opens that tab, for the screenshots CI takes.
        static var launch: Screen {
            UserDefaults.standard.string(forKey: "screen").flatMap(Screen.init) ?? .test
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $screen) {
                Tab("Full test", systemImage: "checklist", value: Screen.test) { FullTestView() }
                Tab("Speakers", systemImage: "hifispeaker.2", value: Screen.speakers) { SpeakersView() }
                Tab("Movement", systemImage: "move.3d", value: Screen.movement) { MovementView() }
                Tab("Formats", systemImage: "waveform", value: Screen.formats) { FormatsView() }
                Tab("Status", systemImage: "info.circle", value: Screen.status) { StatusView() }
            }
            .background(Theme.background.ignoresSafeArea())
            .tint(Theme.sage)
            .environment(engine)
            .environment(results)
            .onChange(of: screen) { engine.release() }
            .onChange(of: phase) { if phase == .background { engine.release() } }
        }
    }
}
