import Foundation

/// Who decodes the sound.
enum Decoder: String, CaseIterable, Identifiable {
    case appleTV, soundbar
    var id: Self { self }
    var title: String { self == .appleTV ? "Apple TV decodes" : "Passthrough" }
    var explanation: String {
        self == .appleTV
            ? "Apple TV unpacks the sound and sends it on as Dolby MAT (Atmos) or PCM. This is how every normal app works."
            : "The soundbar gets the original stream and unpacks it itself. Experimental: Apple TV can't mark the stream as compressed, so the soundbar has to notice by itself."
    }
}

/// A compressed stream wrapped for passthrough (IEC 61937), zlib-compressed in the bundle.
struct Bitstream: Hashable {
    let codec: String
    let file: String
    let channels: Int
    let sampleRate: Double

    init(_ codec: String, _ name: String, channels: Int = 2, kHz: Double) {
        self.codec = codec
        file = "bitstream/\(name).z"
        self.channels = channels
        sampleRate = kHz * 1000
    }

    func seconds(byteCount: Int) -> Double { Double(byteCount) / Double(channels * 2) / sampleRate }
}

/// One sound format to try.
struct SoundTest: Identifiable, Hashable {
    enum Family: String, CaseIterable, Identifiable {
        case atmos = "Dolby Atmos", dolby = "Dolby surround", dts = "DTS", lossless = "Lossless", everyday = "Everyday"
        var id: Self { self }
    }

    enum Source: Hashable {
        case file(String)
        /// Our own Apple Positional Audio, which needs the Atmos switch.
        case ownAtmos(String)
        case stream(URL)

        var url: URL? {
            switch self {
            case .file(let path), .ownAtmos(let path): Media.url(path)
            case .stream(let url): url
            }
        }
    }

    let id: String
    let family: Family
    let name: String
    let detail: String
    var hasVideo = false
    var system: Source?
    var bitstream: Bitstream?
    /// What the soundbar should show, per decoder.
    var systemShows = "Multichannel PCM"
    var bitstreamShows = ""
    /// Why one of the two is not possible.
    var whyNot = ""

    func isAvailable(_ decoder: Decoder) -> Bool {
        switch decoder {
        case .appleTV: system?.url != nil
        case .soundbar: bitstream.map { Media.url($0.file) != nil } ?? false
        }
    }

    func shows(_ decoder: Decoder) -> String { decoder == .appleTV ? systemShows : bitstreamShows }
}

extension SoundTest {
    private static let noTrueHD = "Apple TV has no TrueHD decoder. Players such as Infuse unpack it themselves, without the heights."
    private static let noDTS = "Apple TV has no DTS decoder. Players such as Infuse unpack it themselves."
    private static let alreadyPlain = "Nothing to pass through: Apple TV already hands this over as plain PCM."
    private static let notForSoundbars = "Soundbars don't take this format over HDMI, so Apple TV always decodes it."

    static let all: [SoundTest] = [
        SoundTest(id: "atmos-voice", family: .atmos, name: "Dolby Digital Plus Atmos",
                  detail: "Dolby's own speaker check, 640 kbps. The format Netflix, Disney+ and Apple TV+ use.",
                  hasVideo: true, system: .file("dolby/atmos-voice.mp4"),
                  bitstream: Bitstream("Dolby Digital Plus", "atmos-voice", kHz: 192),
                  systemShows: "Dolby Atmos", bitstreamShows: "Dolby Atmos"),
        SoundTest(id: "atmos-special", family: .atmos, name: "Atmos decoder check",
                  detail: "Dolby's specially made clip for telling real Atmos decoding from plain 5.1.",
                  hasVideo: true, system: .file("dolby/atmos-special.mp4"),
                  bitstream: Bitstream("Dolby Digital Plus", "atmos-special", kHz: 192),
                  systemShows: "Dolby Atmos", bitstreamShows: "Dolby Atmos"),
        SoundTest(id: "atmos-music", family: .atmos, name: "Atmos music, high bit rate",
                  detail: "A minute of Dolby's music clip at 1024 kbps.",
                  hasVideo: true, system: .file("dolby/atmos-music.mp4"),
                  bitstream: Bitstream("Dolby Digital Plus", "atmos-music", kHz: 192),
                  systemShows: "Dolby Atmos", bitstreamShows: "Dolby Atmos"),
        SoundTest(id: "atmos-514", family: .atmos, name: "Atmos 5.1.4, low bit rate",
                  detail: "Channel-based Atmos at 448 kbps, as used for live TV.",
                  hasVideo: true, system: .file("dolby/atmos-514.mp4"),
                  bitstream: Bitstream("Dolby Digital Plus", "atmos-514", kHz: 192),
                  systemShows: "Dolby Atmos", bitstreamShows: "Dolby Atmos"),
        SoundTest(id: "atmos-stream", family: .atmos, name: "Atmos streaming",
                  detail: "Apple's sample film over the internet, exactly like a streaming service.",
                  hasVideo: true,
                  system: .stream(URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/adv_dv_atmos/main.m3u8")!),
                  systemShows: "Dolby Atmos", whyNot: "Streams are unpacked by tvOS; an app never sees the raw sound."),
        SoundTest(id: "truehd-atmos", family: .atmos, name: "Dolby TrueHD Atmos",
                  detail: "The lossless Blu-ray format, 25 seconds from one of your films.",
                  bitstream: Bitstream("TrueHD", "truehd-atmos", channels: 8, kHz: 192),
                  bitstreamShows: "Dolby Atmos", whyNot: noTrueHD),
        SoundTest(id: "apac-714", family: .atmos, name: "Apple Positional Audio 7.1.4",
                  detail: "Twelve separate speaker channels at 3 Mbps. The way newer players bring TrueHD heights to Apple TV.",
                  system: .ownAtmos("voice-714.mp4"), systemShows: "Dolby Atmos", whyNot: notForSoundbars),
        SoundTest(id: "apac-916", family: .atmos, name: "Apple Positional Audio 9.1.6",
                  detail: "Sixteen channels. Apple TV folds the wide and top-middle ones into 7.1.4.",
                  system: .ownAtmos("voice-916.mp4"), systemShows: "Dolby Atmos", whyNot: notForSoundbars),

        SoundTest(id: "ac3", family: .dolby, name: "Dolby Digital 5.1", detail: "AC-3 at 640 kbps: DVDs and TV channels.",
                  system: .file("formats/ac351.mp4"), bitstream: Bitstream("Dolby Digital", "ac351", kHz: 48),
                  bitstreamShows: "Dolby Audio / Dolby Digital"),
        SoundTest(id: "eac3", family: .dolby, name: "Dolby Digital Plus 5.1", detail: "E-AC-3 at 768 kbps, without Atmos.",
                  system: .file("formats/eac351.mp4"), bitstream: Bitstream("Dolby Digital Plus", "eac351", kHz: 192),
                  bitstreamShows: "Dolby Audio / Dolby Digital Plus"),
        SoundTest(id: "truehd", family: .dolby, name: "Dolby TrueHD 5.1", detail: "Lossless Blu-ray sound without Atmos.",
                  bitstream: Bitstream("TrueHD", "truehd51", channels: 8, kHz: 192),
                  bitstreamShows: "Dolby Audio / Dolby TrueHD", whyNot: noTrueHD),

        SoundTest(id: "dts", family: .dts, name: "DTS 5.1", detail: "The DTS core at 1.5 Mbps: DVDs and older Blu-rays.",
                  bitstream: Bitstream("DTS", "dts51", kHz: 48), bitstreamShows: "DTS", whyNot: noDTS),
        SoundTest(id: "dtshd", family: .dts, name: "DTS-HD Master Audio 7.1", detail: "Lossless Blu-ray sound, 12 seconds.",
                  bitstream: Bitstream("DTS-HD", "dtshd71", channels: 8, kHz: 192),
                  bitstreamShows: "DTS-HD MA", whyNot: noDTS),
        SoundTest(id: "dtshd-compact", family: .dts, name: "DTS-HD Master Audio, two-channel link",
                  detail: "The same clip squeezed through a stereo link, for soundbars that miss the eight-channel one.",
                  bitstream: Bitstream("DTS-HD", "dtshd71-compact", kHz: 192),
                  bitstreamShows: "DTS-HD MA", whyNot: noDTS),
        SoundTest(id: "dtsx", family: .dts, name: "DTS:X 7.1.4",
                  detail: "Only for the soundbar's display: a tiny sample on repeat, so it sounds like a quiet buzz.",
                  bitstream: Bitstream("DTS:X", "dtsx", channels: 8, kHz: 192),
                  bitstreamShows: "DTS:X", whyNot: noDTS),

        SoundTest(id: "pcm51", family: .lossless, name: "PCM 5.1", detail: "Uncompressed, 24-bit, 48 kHz.",
                  system: .file("formats/pcm51.wav"), whyNot: alreadyPlain),
        SoundTest(id: "pcm71", family: .lossless, name: "PCM 7.1", detail: "Uncompressed, 24-bit, 48 kHz.",
                  system: .file("formats/pcm71.wav"), whyNot: alreadyPlain),
        SoundTest(id: "flac51", family: .lossless, name: "FLAC 5.1", detail: "Lossless, 24-bit.",
                  system: .file("formats/flac51.flac"), whyNot: notForSoundbars),
        SoundTest(id: "flac71", family: .lossless, name: "FLAC 7.1", detail: "Lossless, 24-bit.",
                  system: .file("formats/flac71.flac"), whyNot: notForSoundbars),
        SoundTest(id: "alac51", family: .lossless, name: "Apple Lossless 5.1", detail: "ALAC, 24-bit.",
                  system: .file("formats/alac51.m4a"), whyNot: notForSoundbars),

        SoundTest(id: "aac51", family: .everyday, name: "AAC 5.1", detail: "512 kbps, common in web video.",
                  system: .file("formats/aac51.m4a"), whyNot: notForSoundbars),
        SoundTest(id: "aac71", family: .everyday, name: "AAC 7.1", detail: "512 kbps.",
                  system: .file("formats/aac71.m4a"), whyNot: notForSoundbars),
        SoundTest(id: "aac20", family: .everyday, name: "AAC stereo", detail: "256 kbps: YouTube, Apple Music.",
                  system: .file("formats/aac20.m4a"), systemShows: "PCM", whyNot: notForSoundbars),
        SoundTest(id: "heaac20", family: .everyday, name: "HE-AAC stereo", detail: "64 kbps: radio streams.",
                  system: .file("formats/heaac20.m4a"), systemShows: "PCM", whyNot: notForSoundbars),
        SoundTest(id: "mp320", family: .everyday, name: "MP3 stereo", detail: "320 kbps.",
                  system: .file("formats/mp320.mp3"), systemShows: "PCM", whyNot: notForSoundbars),
        SoundTest(id: "opus20", family: .everyday, name: "Opus stereo", detail: "160 kbps: web video, voice calls.",
                  system: .file("formats/opus20.caf"), systemShows: "PCM", whyNot: notForSoundbars),
    ]

    static func named(_ id: String) -> SoundTest { all.first { $0.id == id }! }
}
