import AVFAudio

/// What tvOS is sending over HDMI right now, and the session setup both kinds of playback need.
struct HDMIOutput: Equatable {
    var routeName = "–"
    var isHDMI = false
    var format = ""
    var channels = 0
    var sampleRate = 0.0
    var atmosAvailable: Bool?

    static var session: AVAudioSession { .sharedInstance() }

    static func read() -> HDMIOutput {
        let outputs = session.currentRoute.outputs
        return HDMIOutput(
            routeName: outputs.first?.portName ?? "No output",
            isHDMI: !outputs.isEmpty && outputs.allSatisfy { $0.portType == .HDMI },
            format: hardwareFormat ?? "",
            channels: session.outputNumberOfChannels,
            sampleRate: session.sampleRate,
            atmosAvailable: atmosAvailable)
    }

    var isMAT: Bool { format == "mat+" }

    /// In words, for the status bar.
    var summary: String {
        let kHz = sampleRate.truncatingRemainder(dividingBy: 1000) == 0
            ? "\(Int(sampleRate / 1000)) kHz" : String(format: "%.1f kHz", sampleRate / 1000)
        if isMAT { return "Dolby MAT, \(kHz)" }
        return "PCM, \(channels) ch, \(kHz)"
    }

    // MARK: Session setup

    /// For everything Apple TV decodes itself.
    static func prepareForSystemPlayback() throws {
        try session.setCategory(.playback, mode: .moviePlayback)
        try session.setSupportsMultichannelContent(true)
        try? session.setPreferredOutputNumberOfChannels(0)
        try? session.setPreferredSampleRate(48_000)
        try session.setActive(true)
    }

    // MARK: Private getters
    // tvOS has no public way to tell Dolby MAT from PCM. This app is sideloaded, so it asks the session.

    private static var hardwareFormat: String? {
        let selector = NSSelectorFromString("audioFormat")
        guard session.responds(to: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Int
        let code = unsafeBitCast(session.method(for: selector), to: Getter.self)(session, selector)
        let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - $0 * 8)) }
        return bytes.allSatisfy { (32..<127).contains($0) } ? String(decoding: bytes, as: UTF8.self) : nil
    }

    private static var atmosAvailable: Bool? {
        let selector = NSSelectorFromString("isDolbyAtmosAvailable")
        guard session.responds(to: selector) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(session.method(for: selector), to: Getter.self)(session, selector)
    }
}
