import SwiftUI

/// The guided test: one sound at a time, one question each, then a verdict.
struct FullTestView: View {
    @Environment(SoundEngine.self) private var engine
    @Environment(Results.self) private var results
    @State private var step: Int?
    @State private var asking = false

    var body: some View {
        Group {
            if let step { running(TestStep.all[step], number: step + 1) } else { overview }
        }
        .onAppear { LaunchOption.play.flatMap(Int.init).map(begin) }
        .onChange(of: engine.state) {
            guard step != nil else { return }
            switch engine.state {
            case .finished, .failed: asking = true
            default: break
            }
        }
    }

    // MARK: Overview

    private var answered: [(TestStep, Results.Mark)] {
        TestStep.all.compactMap { step in results[step.id].map { (step, $0) } }
    }

    private var verdict: (String, String) {
        let bad = answered.filter { $0.1 != .good }
        if answered.isEmpty { return ("Test your Atmos setup", "\(TestStep.all.count) short sounds, about three minutes. After each one, say what you heard.") }
        if answered.count < TestStep.all.count { return ("Not finished", "\(answered.count) of \(TestStep.all.count) steps answered.") }
        if bad.isEmpty { return ("Everything works", "Atmos reaches your soundbar, and every speaker plays its own part.") }
        return ("\(bad.count) \(bad.count == 1 ? "thing" : "things") to look at", "The advice is next to each one.")
    }

    private var overview: some View {
        HStack(alignment: .top, spacing: 70) {
            VStack(alignment: .leading, spacing: 30) {
                Text(verdict.0).font(.title.bold())
                Text(verdict.1).foregroundStyle(.secondary)
                Button { begin(0) } label: {
                    Label(answered.isEmpty ? "Start" : "Start again", systemImage: "play.fill")
                        .font(.headline).padding(.horizontal, 50).padding(.vertical, 22)
                }
                .buttonStyle(PanelButton(selected: true, radius: 44))
                if engine.output.atmosAvailable == false {
                    Label("Apple TV says this output has no Dolby Atmos. Check Settings › Video and Audio › Audio Format.",
                          systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Theme.terracotta)
                }
                OutputBadge()
            }
            .frame(width: 620, alignment: .leading)
            .focusSection()

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(Array(TestStep.all.enumerated()), id: \.element.id) { index, step in
                        Button { begin(index) } label: { row(step) }.buttonStyle(PanelButton())
                    }
                }
                .padding(20)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func row(_ step: TestStep) -> some View {
        let mark = results[step.id]
        return HStack(spacing: 24) {
            Image(systemName: mark?.icon ?? step.icon).font(.title3)
                .foregroundStyle(mark?.color ?? Theme.sand).frame(width: 60, height: 60).background(Theme.ink, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.headline)
                Text(mark.map { $0 == .good ? "Works" : step.advice } ?? step.question).font(.caption).opacity(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
    }

    // MARK: Running

    private func running(_ step: TestStep, number: Int) -> some View {
        VStack(spacing: 26) {
            Text("\(number) of \(TestStep.all.count)").font(.caption).foregroundStyle(.secondary)
            Text(step.title).font(.title2.bold())
            picture(step).frame(maxWidth: 1100, maxHeight: .infinity)
            EngineLine().font(.callout)
            Text(step.question).font(.title3)
            if asking {
                HStack(spacing: 18) {
                    ForEach(Results.Mark.allCases) { mark in
                        answer(mark.title, mark.icon) { results[step.id] = mark; next() }
                    }
                }
                .focusSection()
                HStack(spacing: 18) {
                    answer("Again", "arrow.clockwise") { begin(number - 1) }
                    answer("Skip", "forward.fill") { next() }
                }
                .focusSection()
            } else {
                Text("Back: stop").font(.caption).foregroundStyle(.secondary).padding(20).focusable()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onExitCommand { if asking { close() } else { engine.stop(); asking = true } }
    }

    @ViewBuilder private func picture(_ step: TestStep) -> some View {
        switch step.sound {
        case .speakers: SpeakerMap(active: engine.speaker)
        case .move(let id):
            let move = Media.info.moves.first { $0.id == id }
            RoomBackdrop(sound: engine.state == .playing ? move?.position(at: engine.time) : nil)
        case .clip: PlayerSurface(player: engine.player).aspectRatio(16 / 9, contentMode: .fit)
        }
    }

    private func answer(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(title, systemImage: icon).font(.callout.weight(.semibold)).padding(.horizontal, 28).padding(.vertical, 18) }
            .buttonStyle(PanelButton(radius: 36))
    }

    private func begin(_ index: Int) {
        step = index
        asking = false
        switch TestStep.all[index].sound {
        case .speakers(let speakers): engine.play(speakers, signal: .voice)
        case .move(let id): play("move-\(id).mp4", ownAtmos: true)
        case .clip(let path): play(path, ownAtmos: false)
        }
    }

    private func play(_ path: String, ownAtmos: Bool) {
        guard let url = Media.url(path) else { asking = true; return }
        engine.play(url, ownAtmos: ownAtmos)
    }

    private func next() {
        guard let step, step + 1 < TestStep.all.count else { return close() }
        begin(step + 1)
    }

    private func close() {
        engine.release()
        step = nil
        asking = false
    }
}

/// One step of the guided test.
struct TestStep: Identifiable {
    enum Sound {
        case clip(String)
        case speakers([Speaker])
        case move(String)
    }

    let id: String
    let title: String
    let icon: String
    let question: String
    /// What to do when it doesn't work.
    let advice: String
    let sound: Sound

    static let all = [
        TestStep(id: "step-atmos", title: "Atmos signal", icon: "checkmark.seal", question: "Does the soundbar show Dolby Atmos?",
                 advice: "Set Apple TV's Audio Format to Auto with Dolby Atmos on. If a TV sits in between, it needs eARC set to pass-through.",
                 sound: .clip("dolby/atmos-voice.mp4")),
        TestStep(id: "step-ear", title: "Speakers around you", icon: "hifispeaker.2", question: "Did each name come from its own place?",
                 advice: "If left and right are swapped, the rear speakers are on the wrong sides. If one is silent, check its power and link light.",
                 sound: .speakers(Speaker.earLevel)),
        TestStep(id: "step-ceiling", title: "Ceiling speakers", icon: "arrow.up.to.line", question: "Did all four voices come from above?",
                 advice: "Raise the top channel levels in the soundbar's settings, and keep the space above its top drivers clear.",
                 sound: .speakers(Speaker.ceiling)),
        TestStep(id: "step-rise", title: "Rising sound", icon: "arrow.up.and.down", question: "Did it climb from the TV to the ceiling and back?",
                 advice: "The ceiling and front levels don't match. Even them out in the soundbar's settings.", sound: .move("rise")),
        TestStep(id: "step-overhead", title: "Ceiling circle", icon: "arrow.trianglehead.clockwise", question: "Did it circle smoothly above you?",
                 advice: "If it jumps or drops to ear level, one top channel is too quiet. Play Speakers › Ceiling only to find it.", sound: .move("overhead")),
        TestStep(id: "step-flyover", title: "Fly-over", icon: "airplane", question: "Did it pass overhead, from the TV to behind you?",
                 advice: "If it stops at the TV, the rear speakers' top drivers are not heard. Raise the rear top level.", sound: .move("flyover")),
        TestStep(id: "step-sync", title: "Lip sync", icon: "timer", question: "Did flash and beep happen together?",
                 advice: "Run Wireless Audio Sync in Apple TV's settings, or change the sync delay on the soundbar.",
                 sound: .clip("dolby/sync.mp4")),
    ]
}
