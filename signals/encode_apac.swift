// Encodes interleaved Float32 speaker feeds as Apple Positional Audio (APAC) in an MP4.
//
//   encode_apac 7.1.4|9.1.6 feeds.f32 output.mp4
//
// Follows Examples/AtmosAB/make-test-media.swift of SpatialAudioBridge (Apache 2.0).
import AudioToolbox
import Foundation

func check(_ status: OSStatus, _ step: String) {
    guard status != noErr else { return }
    print("\(step) failed: \(status)")
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 4, ["7.1.4", "9.1.6"].contains(arguments[1]) else {
    print("Usage: encode_apac 7.1.4|9.1.6 feeds.f32 output.mp4")
    exit(1)
}
let wide = arguments[1] == "9.1.6"
let channels = wide ? 16 : 12
let frameBytes = channels * 4
var feeds = try Data(contentsOf: URL(fileURLWithPath: arguments[2]))
let output = URL(fileURLWithPath: arguments[3])

var client = AudioStreamBasicDescription(
    mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
    mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
    mBytesPerPacket: UInt32(frameBytes), mFramesPerPacket: 1, mBytesPerFrame: UInt32(frameBytes),
    mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0)
var encoded = AudioStreamBasicDescription(
    mSampleRate: 48_000, mFormatID: kAudioFormatAPAC, mFormatFlags: 0, mBytesPerPacket: 0,
    mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
var layout = AudioChannelLayout()
layout.mChannelLayoutTag = wide ? kAudioChannelLayoutTag_Atmos_9_1_6 : kAudioChannelLayoutTag_Atmos_7_1_4
let layoutSize = UInt32(MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)!)

var created: ExtAudioFileRef?
check(ExtAudioFileCreateWithURL(output as CFURL, kAudioFileMPEG4Type, &encoded, &layout,
                                AudioFileFlags.eraseFile.rawValue, &created), "Create")
let file = created!
check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                              UInt32(MemoryLayout.size(ofValue: client)), &client), "Client format")
check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientChannelLayout, layoutSize, &layout), "Client layout")

var converter: AudioConverterRef?
var size = UInt32(MemoryLayout<AudioConverterRef?>.size)
check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter), "Converter")
var bitRate = UInt32(channels * 256_000)
check(AudioConverterSetProperty(converter!, kAudioConverterEncodeBitRate, 4, &bitRate), "Bit rate")
// A null configuration makes the file pick up the converter's new bit rate.
var config: Unmanaged<CFArray>?
check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig,
                              UInt32(MemoryLayout<Unmanaged<CFArray>?>.size), &config), "Converter config")

let frames = feeds.count / frameBytes
feeds.withUnsafeMutableBytes { raw in
    for start in stride(from: 0, to: frames, by: 4096) {
        let count = min(4096, frames - start)
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
            mNumberChannels: UInt32(channels), mDataByteSize: UInt32(count * frameBytes),
            mData: raw.baseAddress! + start * frameBytes))
        check(ExtAudioFileWrite(file, UInt32(count), &list), "Write")
    }
}
check(ExtAudioFileDispose(file), "Close")
print("\(output.lastPathComponent): \(channels) channels, \(frames / 48_000) s")
