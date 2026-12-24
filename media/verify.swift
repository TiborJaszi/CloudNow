// Decodes every channel check with Apple's decoder and makes sure each voice sits in its own speaker.
//
//   verify MEDIA_FOLDER
import AVFoundation
import Foundation

struct Section: Decodable { let speaker: String; let start: Double; let length: Double }
struct Info: Decodable { let voice, noise, voice916, voice20, voice51, voice71: [Section] }

let media = URL(fileURLWithPath: CommandLine.arguments[1])
let info = try JSONDecoder().decode(Info.self, from: Data(contentsOf: media.appendingPathComponent("media.json")))

/// Our speaker names for Core Audio's channel labels. 
func speaker(_ label: AudioChannelLabel, of count: Int) -> String {
    switch label {
    case kAudioChannelLabel_Left: "L"
    case kAudioChannelLabel_Right: "R"
    case kAudioChannelLabel_Center: "C"
    case kAudioChannelLabel_LFEScreen: "LFE"
    case kAudioChannelLabel_LeftSurround, kAudioChannelLabel_LeftSideSurround: "Ls"
    case kAudioChannelLabel_RightSurround, kAudioChannelLabel_RightSideSurround: "Rs"
    // The one surround pair of 5.1 counts as "rear" in some formats (FLAC).
    case kAudioChannelLabel_RearSurroundLeft: count == 6 ? "Ls" : "Lrs"
    case kAudioChannelLabel_RearSurroundRight: count == 6 ? "Rs" : "Rrs"
    case kAudioChannelLabel_LeftWide: "Lw"
    case kAudioChannelLabel_RightWide: "Rw"
    case kAudioChannelLabel_VerticalHeightLeft, kAudioChannelLabel_LeftTopFront: "Ltf"
    case kAudioChannelLabel_VerticalHeightRight, kAudioChannelLabel_RightTopFront: "Rtf"
    case kAudioChannelLabel_LeftTopMiddle: "Ltm"
    case kAudioChannelLabel_RightTopMiddle: "Rtm"
    case kAudioChannelLabel_TopBackLeft, kAudioChannelLabel_LeftTopRear: "Ltr"
    case kAudioChannelLabel_TopBackRight, kAudioChannelLabel_RightTopRear: "Rtr"
    default: "?\(label)"
    }
}

func labels(_ format: AVAudioFormat) -> [String] {
    let count = Int(format.channelCount)
    guard let tag = format.channelLayout?.layoutTag else { return count == 2 ? ["L", "R"] : [] }
    if tag == kAudioChannelLayoutTag_UseChannelDescriptions {
        let layout = format.channelLayout!.layout
        let offset = MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)!
        let descriptions = (UnsafeRawPointer(layout) + offset).assumingMemoryBound(to: AudioChannelDescription.self)
        return (0..<count).map { speaker(descriptions[$0].mChannelLabel, of: count) }
    }
    var wanted = tag
    var size: UInt32 = 0
    guard AudioFormatGetPropertyInfo(kAudioFormatProperty_ChannelLayoutForTag, 4, &wanted, &size) == noErr else { return [] }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 8)
    defer { raw.deallocate() }
    guard AudioFormatGetProperty(kAudioFormatProperty_ChannelLayoutForTag, 4, &wanted, &size, raw) == noErr else { return [] }
    let offset = MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)!
    let descriptions = (raw + offset).assumingMemoryBound(to: AudioChannelDescription.self)
    return (0..<count).map { speaker(descriptions[$0].mChannelLabel, of: count) }
}

/// AVAudioFile throws an Objective-C exception on Opus in MP4, so that one is read the way AVPlayer does.
func checkOpus(_ name: String) throws -> [String] {
    let asset = AVURLAsset(url: media.appendingPathComponent(name))
    guard let track = asset.tracks(withMediaType: .audio).first else { return ["no audio track"] }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000,
    ])
    reader.add(output)
    guard reader.startReading() else { return ["\(reader.error as Error?)"] }
    var samples: [Float] = []
    while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
        var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: part.count * 4, destination: &part)
        samples += part
    }
    return info.voice20.enumerated().compactMap { channel, section in
        let start = Int((section.start + 0.2) * 48_000) * 2, end = start + Int((section.length - 0.4) * 48_000) * 2
        guard end <= samples.count else { return "\(section.speaker) is cut off" }
        let energy = (0..<2).map { c in stride(from: start + c, to: end, by: 2).reduce(0.0) { $0 + Double(samples[$1] * samples[$1]) } }
        return energy[channel] > 100 * max(energy[1 - channel], 1e-9) ? nil : "\(section.speaker) is wrong"
    }
}

/// Problems found, empty when every section plays from the right speaker only.
func check(_ name: String, _ sections: [Section]) throws -> [String] {
    let file = try AVAudioFile(forReading: media.appendingPathComponent(name))
    let format = file.processingFormat
    let names = labels(format)
    guard names.count == Int(format.channelCount) else { return ["no channel layout"] }
    var problems: [String] = []
    for section in sections {
        let count = AVAudioFrameCount((section.length - 0.4) * format.sampleRate)
        file.framePosition = AVAudioFramePosition((section.start + 0.2) * format.sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        try file.read(into: buffer, frameCount: count)
        let energy = (0..<Int(format.channelCount)).map { channel in
            (0..<Int(buffer.frameLength)).reduce(0.0) { $0 + pow(Double(buffer.floatChannelData![channel][$1]), 2) }
        }
        let loudest = energy.indices.max { energy[$0] < energy[$1] }!
        let rest = energy.enumerated().filter { $0.offset != loudest }.map(\.element).max() ?? 0
        let separation = 10 * log10(energy[loudest] / max(rest, 1e-12))
        if energy[loudest] < 1e-3 { problems.append("\(section.speaker) is silent") }
        else if names[loudest] != section.speaker { problems.append("\(section.speaker) plays from \(names[loudest])") }
        else if separation < 20 { problems.append("\(section.speaker) leaks, \(Int(separation)) dB") }
    }
    return problems
}

var checks: [(String, [Section])] = [
    ("voice-714.mp4", info.voice), ("noise-714.mp4", info.noise), ("voice-916.mp4", info.voice916),
]
let formats = try FileManager.default.contentsOfDirectory(atPath: media.appendingPathComponent("formats").path).sorted()
for name in formats {
    let stem = (name as NSString).deletingPathExtension
    checks.append(("formats/\(name)", stem.hasSuffix("71") ? info.voice71 : stem.hasSuffix("51") ? info.voice51 : info.voice20))
}
var failed = false
for (name, sections) in checks {
    let problems: [String]
    do { problems = try name.contains("opus") ? checkOpus(name) : check(name, sections) } catch { problems = ["\(error)"] }
    print("\(problems.isEmpty ? "ok  " : "FAIL") \(name) \(problems.joined(separator: "; "))")
    failed = failed || !problems.isEmpty
}
exit(failed ? 1 : 0)
