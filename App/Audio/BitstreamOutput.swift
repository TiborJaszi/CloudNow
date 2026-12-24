import AudioToolbox
import AVFAudio

/// Sends a compressed stream to the soundbar undecoded.
///
/// tvOS has no API for this, but it passes PCM through unchanged. So the stream is wrapped in IEC 61937 bursts
/// (the way S/PDIF and HDMI carry Dolby and DTS) and played as if it were 16-bit PCM; the soundbar finds the
/// sync words and decodes what is inside. Any mixing, resampling or volume change on the way turns it into
/// static. What it takes was worked out by the AetherEngine testers:
/// - Remote IO, with 16-bit samples and no channel layout, so nothing is converted;
/// - the default session mode: movie playback adds dialogue processing;
/// - the mix timed by the HDMI output's own clock, through an undocumented property.
final class BitstreamOutput {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static let mediaClockProperty: AudioUnitPropertyID = 2024

    let channels: Int
    let sampleRate: Double
    private let bytes: UnsafeMutableRawPointer
    private let byteCount: Int
    private var unit: AudioUnit?
    private var clockUID: CFString?

    // Written by the render callback only; the main actor just reads them for display.
    private var position = 0
    private var silentBytes: Int
    private var sawHDMIClock = false

    init(payload: Data, channels: Int, sampleRate: Double) {
        self.channels = channels
        self.sampleRate = sampleRate
        byteCount = payload.count
        bytes = .allocate(byteCount: max(payload.count, 1), alignment: 16)
        payload.withUnsafeBytes { source in
            if let base = source.baseAddress { bytes.copyMemory(from: base, byteCount: source.count) }
        }
        silentBytes = Int(sampleRate * 0.5) * channels * 2
    }

    deinit {
        stop()
        bytes.deallocate()
    }

    var isFinished: Bool { position >= byteCount }
    var progress: Double { byteCount == 0 ? 1 : Double(position) / Double(byteCount) }
    /// On the wrong clock the bursts arrive as noise. The HDMI clock is never exactly 1.0 against host time.
    var runsOnHDMIClock: Bool { sawHDMIClock }

    // MARK: Session

    /// Brings the output to the exact channel count and rate the stream needs. Takes a few seconds.
    static func prepareSession(channels: Int, sampleRate: Double) async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setSupportsMultichannelContent(true)
        try session.setActive(true)
        guard HDMIOutput.read().isHDMI else {
            throw Failure("Sound is going to \(HDMIOutput.read().routeName), not HDMI. Passthrough only works over HDMI.")
        }

        // An Atmos link stays up for a few seconds after Atmos played. If it never ends, tvOS is set to keep it.
        for _ in 0..<8 where session.outputNumberOfChannels > 8 {
            try? session.setPreferredOutputNumberOfChannels(2)
            try? session.setPreferredOutputNumberOfChannels(0)
            try await Task.sleep(for: .seconds(0.5))
        }
        guard session.outputNumberOfChannels <= 8 else {
            throw Failure("Apple TV keeps the output in Dolby MAT. Turn off Continuous Audio Connection in Settings › Video and Audio › Audio Format.")
        }

        // Ask for the count, then drop the preference: a standing one changes the samples on some soundbars.
        if channels > 2 || session.outputNumberOfChannels != channels {
            try? session.setPreferredOutputNumberOfChannels(channels)
        }
        try? session.setPreferredOutputNumberOfChannels(0)
        try session.setPreferredSampleRate(sampleRate)
        try await Task.sleep(for: .seconds(channels > 2 ? 2 : 1))

        if channels > 2, session.outputNumberOfChannels < channels {
            try? session.setPreferredOutputNumberOfChannels(channels)
            try await Task.sleep(for: .seconds(2))
        }
        guard session.outputNumberOfChannels >= channels else {
            throw Failure("This needs \(channels) HDMI channels, but Apple TV only gets \(session.outputNumberOfChannels) from what it is plugged into.")
        }
        guard session.sampleRate == sampleRate else {
            throw Failure("This needs \(Int(sampleRate / 1000)) kHz, but the output stays at \(Int(session.sampleRate / 1000)) kHz.")
        }
    }

    // MARK: Remote IO

    /// Blocks for about 0.1 s: call it off the main thread.
    func start() throws {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_RemoteIO,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var made: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description),
              AudioComponentInstanceNew(component, &made) == noErr, let unit = made else {
            throw Failure("Apple TV gave no audio output.")
        }
        self.unit = unit

        let frameBytes = UInt32(channels * 2)
        var format = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: frameBytes, mFramesPerPacket: 1, mBytesPerFrame: frameBytes,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16, mReserved: 0)
        let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var callback = AURenderCallbackStruct(inputProc: { context, _, time, _, _, buffers in
            guard let buffers else { return noErr }
            Unmanaged<BitstreamOutput>.fromOpaque(context).takeUnretainedValue().render(time.pointee, into: buffers)
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())

        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, formatSize), "format")
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                                       &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "callback")
        try check(AudioUnitInitialize(unit), "initialize")

        var hardware = AudioStreamBasicDescription()
        var hardwareSize = formatSize
        try check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &hardware, &hardwareSize), "hardware format")
        guard Int(hardware.mChannelsPerFrame) == channels, hardware.mSampleRate == sampleRate else {
            stop()
            throw Failure("Apple TV would convert the stream (\(hardware.mChannelsPerFrame) ch, \(Int(hardware.mSampleRate / 1000)) kHz), which turns it into static.")
        }

        // The clock can only be named on a unit that has run once.
        try check(AudioOutputUnitStart(unit), "start")
        usleep(60_000)
        AudioOutputUnitStop(unit)
        useHDMIClock(unit)
        sawHDMIClock = false
        try check(AudioOutputUnitStart(unit), "restart")
    }

    func stop() {
        guard let unit else { return }
        self.unit = nil
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }

    private func useHDMIClock(_ unit: AudioUnit) {
        guard let uid = AVAudioSession.sharedInstance().currentRoute.outputs.first?.uid else { return }
        let value = uid as CFString
        clockUID = value // Remote IO only gets the reference
        var reference = Unmanaged.passUnretained(value).toOpaque()
        AudioUnitSetProperty(unit, Self.mediaClockProperty, kAudioUnitScope_Input, 0,
                             &reference, UInt32(MemoryLayout<UnsafeMutableRawPointer>.size))
    }

    /// On the audio thread: no locks, no allocation.
    private func render(_ time: AudioTimeStamp, into list: UnsafeMutablePointer<AudioBufferList>) {
        guard let out = list.pointee.mBuffers.mData else { return }
        let wanted = Int(list.pointee.mBuffers.mDataByteSize)
        if time.mFlags.contains(.rateScalarValid), time.mRateScalar != 1 { sawHDMIClock = true }
        if silentBytes > 0 {
            memset(out, 0, wanted)
            silentBytes -= wanted
            return
        }
        let count = min(wanted, byteCount - position)
        if count > 0 { memcpy(out, bytes + position, count) }
        if count < wanted { memset(out + count, 0, wanted - count) }
        position += count
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status != noErr else { return }
        stop()
        throw Failure("The bitstream output failed at “\(step)” (\(status)).")
    }
}
