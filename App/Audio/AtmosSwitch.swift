import AVFoundation

/// Puts the HDMI output into Dolby Atmos for our own 7.1.4 sound.
///
/// Apple Positional Audio carries the height channels, but on its own it leaves the soundbar in PCM. A silent
/// Dolby Digital Plus Atmos stream playing alongside makes tvOS switch to Dolby MAT with 12 channels. The
/// trick and the silent stream come from SpatialAudioBridge (see NOTICE).
@MainActor final class AtmosSwitch {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?

    var isOn: Bool { player != nil }

    /// Returns once the soundbar has had time to change format, so the first word isn't cut off.
    func turnOn() async {
        guard player == nil, let url = Bundle.main.url(forResource: "silent-atmos", withExtension: "mp4") else { return }
        let player = AVQueuePlayer()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        self.player = player
        player.play()
        try? await Task.sleep(for: .seconds(2.5))
    }

    func turnOff() {
        player?.pause()
        looper?.disableLooping()
        player?.removeAllItems()
        looper = nil
        player = nil
    }
}
