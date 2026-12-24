import AVFoundation
import Observation

/// Plays every test and knows what is coming out of the HDMI port. One sound at a time.
@MainActor @Observable final class SoundEngine {
    enum State: Equatable {
        case idle
        case preparing(String)
        case playing
        case finished
        case failed(String)
    }

    private(set) var state = State.idle
    private(set) var output = HDMIOutput.read()
    /// Seconds into the current sound.
    private(set) var time = 0.0
    /// The speaker whose turn it is during a speaker check.
    private(set) var speaker: Speaker?
    private(set) var bitstreamClockOK: Bool?

    let player = AVPlayer()

    @ObservationIgnored private let atmos = AtmosSwitch()
    @ObservationIgnored private var bitstream: BitstreamOutput?
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var loaded: URL?
    @ObservationIgnored private var sessionReady = false

    init() {
        player.actionAtItemEnd = .pause
        Task { [weak self] in
            while let self {
                self.output = .read()
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }

    var isBusy: Bool {
        switch state {
        case .preparing, .playing: true
        default: false
        }
    }

    // MARK: Decoded by Apple TV

    /// Plays a file or stream from the start. `ownAtmos`: our own 7.1.4 sound, which needs the Atmos switch.
    func play(_ url: URL, ownAtmos: Bool, loops: Bool = false) {
        run { engine in
            try await engine.prepareSystem(ownAtmos: ownAtmos)
            try await engine.load(url)
            repeat {
                try await engine.playRange(from: 0, to: nil)
            } while loops
        }
    }

    /// Lets the given speakers play in turn, or one of them over and over.
    func play(_ speakers: [Speaker], signal: Media.Signal, repeats: Bool = false) {
        run { engine in
            guard let url = Media.url(signal.file) else { throw BitstreamOutput.Failure("The test sounds are missing from this build.") }
            try await engine.prepareSystem(ownAtmos: true)
            try await engine.load(url)
            repeat {
                for speaker in speakers {
                    guard let turn = Media.info.turns(signal).first(where: { $0.speaker == speaker.rawValue }) else { continue }
                    engine.speaker = speaker
                    try await engine.playRange(from: turn.start, to: turn.start + turn.length)
                }
            } while repeats
        }
    }

    // MARK: Passthrough

    func playBitstream(_ stream: Bitstream) {
        run { engine in
            engine.state = .preparing("Getting the HDMI output ready for raw \(stream.codec)…")
            engine.unloadSystem()
            guard let url = Media.url(stream.file) else { throw BitstreamOutput.Failure("This test file is missing from this build.") }
            let payload = try await Task.detached(priority: .userInitiated) {
                try (Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data
            }.value
            try await BitstreamOutput.prepareSession(channels: stream.channels, sampleRate: stream.sampleRate)
            let output = BitstreamOutput(payload: payload, channels: stream.channels, sampleRate: stream.sampleRate)
            engine.bitstream = output
            try await Task.detached(priority: .userInitiated) { try output.start() }.value
            try Task.checkCancellation()
            engine.state = .playing
            while !output.isFinished {
                try await Task.sleep(for: .milliseconds(100))
                engine.time = output.progress * stream.seconds(byteCount: payload.count)
                if engine.time > 1 { engine.bitstreamClockOK = output.runsOnHDMIClock }
            }
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    // MARK: Stopping

    func stop() {
        job?.cancel()
        job = nil
        player.pause()
        bitstream?.stop()
        bitstream = nil
        speaker = nil
        state = .idle
    }

    /// Also lets the soundbar leave Atmos. For when the user leaves a screen or the app.
    func release() {
        stop()
        unloadSystem()
        try? HDMIOutput.session.setPreferredSampleRate(48_000)
    }

    // MARK: Steps

    private func run(_ steps: @escaping @MainActor (SoundEngine) async throws -> Void) {
        stop()
        time = 0
        bitstreamClockOK = nil
        state = .preparing("Loading…")
        job = Task { [weak self] in
            guard let self else { return }
            do {
                try await steps(self)
                try Task.checkCancellation()
                self.finish(.finished)
            } catch is CancellationError {
                // stop() already cleaned up, and a newer sound may be running.
            } catch {
                if !Task.isCancelled { self.finish(.failed(error.localizedDescription)) }
            }
        }
    }

    private func finish(_ result: State) {
        player.pause()
        bitstream?.stop()
        bitstream = nil
        speaker = nil
        state = result
    }

    private func prepareSystem(ownAtmos: Bool) async throws {
        if !sessionReady {
            try HDMIOutput.prepareForSystemPlayback()
            sessionReady = true
        }
        if ownAtmos {
            if !atmos.isOn { state = .preparing("Switching the soundbar to Atmos…") }
            await atmos.turnOn()
        } else {
            atmos.turnOff() // a second Atmos stream makes Dolby Digital Plus stutter
        }
        try Task.checkCancellation()
    }

    private func load(_ url: URL) async throws {
        if loaded != url || player.currentItem?.status == .failed {
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            loaded = url
        }
        let deadline = Date().addingTimeInterval(20)
        while player.currentItem?.status != .readyToPlay {
            if player.currentItem?.status == .failed {
                throw player.currentItem?.error ?? BitstreamOutput.Failure("Apple TV can't play this file.")
            }
            guard Date() < deadline else { throw BitstreamOutput.Failure("It did not load within 20 seconds.") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Plays part of the loaded item and returns at its end.
    private func playRange(from start: Double, to end: Double?) async throws {
        await player.seek(to: CMTime(seconds: start, preferredTimescale: 48_000), toleranceBefore: .zero, toleranceAfter: .zero)
        try Task.checkCancellation()
        player.play()
        state = .playing
        let duration = player.currentItem?.duration.seconds ?? .infinity
        let stopAt = end ?? (duration.isFinite ? duration - 0.05 : .infinity)
        while player.currentTime().seconds < stopAt {
            if player.currentItem?.status == .failed {
                throw player.currentItem?.error ?? BitstreamOutput.Failure("Playback stopped.")
            }
            time = player.currentTime().seconds
            try await Task.sleep(for: .milliseconds(30))
        }
        player.pause()
    }

    private func unloadSystem() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        loaded = nil
        atmos.turnOff()
        sessionReady = false
    }
}
