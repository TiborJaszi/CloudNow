@preconcurrency import CoreVideo
import Foundation
import os
@preconcurrency import VideoToolbox

private nonisolated let colorShareLog = Logger(subsystem: "com.owenselles.CloudNow2", category: "ColorShare")

/// The colors of the picture for lights behind the TV: the frame shrunk to 64 x 36 pixels (9 KB),
/// POSTed to a server on the local network that works out each light's color. The frame's own color
/// space is kept; the address says whether it's HDR (`?hdr=1`: PQ, BT.2020). One is sent at a time,
/// frames that arrive meanwhile are skipped, so the stream never waits. The server's reply sets the
/// pace: `{"every": seconds}`, a long one when this TV's lights don't follow.
nonisolated final class CloudColorShare: @unchecked Sendable {
    static let shared = CloudColorShare()

    static let enabledDefaultsKey = "colorShare.enabled"
    static let addressDefaultsKey = "colorShare.address"
    static let defaultAddress = "http://192.168.31.95:8804/game"

    private static let width = 64
    private static let height = 36
    private static let failureInterval: TimeInterval = 10
    private static let intervalRange: ClosedRange<TimeInterval> = 0.02 ... 60

    private struct State {
        var isSending = false
        var lastOfferTime: TimeInterval = 0
        var interval: TimeInterval = 1
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "com.owenselles.CloudNow2.color-share", qos: .userInitiated)
    /// Only used on `queue`.
    private var transferSession: VTPixelTransferSession?
    private var transferIsHDR: Bool?
    private var small: CVPixelBuffer?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2
        return URLSession(configuration: configuration)
    }()

    private init() {}

    static var address: String? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: enabledDefaultsKey) as? Bool ?? true else { return nil }
        return defaults.string(forKey: addressDefaultsKey) ?? defaultAddress
    }

    /// Called for every decoded frame, on the render queue: cheap unless a frame is due.
    func offer(_ pixelBuffer: CVPixelBuffer) {
        let now = Self.now
        let isDue = state.withLock { state in
            guard !state.isSending, now - state.lastOfferTime >= state.interval else { return false }
            state.lastOfferTime = now
            state.isSending = true
            return true
        }
        guard isDue else { return }
        queue.async { [self] in
            let isHDR = Self.isHDR(pixelBuffer)
            guard let address = Self.address,
                  let endpoint = URL(string: address + (isHDR ? "?hdr=1" : "?hdr=0")),
                  let pixels = shrink(pixelBuffer, isHDR: isHDR)
            else {
                finish(interval: Self.failureInterval)
                return
            }
            send(pixels, to: endpoint)
        }
    }

    private static func isHDR(_ pixelBuffer: CVPixelBuffer) -> Bool {
        let transfer = CVBufferCopyAttachment(pixelBuffer, kCVImageBufferTransferFunctionKey, nil) as? String
        return transfer == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String
    }

    /// 64 x 36 pixels, 4 bytes each (blue, green, red, unused), row by row.
    private func shrink(_ source: CVPixelBuffer, isHDR: Bool) -> Data? {
        guard let transferSession = transferSession(isHDR: isHDR), let small = small ?? makeSmallBuffer() else { return nil }
        let status = VTPixelTransferSessionTransferImage(transferSession, from: source, to: small)
        guard status == noErr else {
            colorShareLog.debug("Frame conversion failed: \(status)")
            return nil
        }
        CVPixelBufferLockBaseAddress(small, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(small, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(small) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(small)
        var pixels = Data(capacity: Self.width * Self.height * 4)
        for row in 0 ..< Self.height {
            pixels.append(Data(bytes: base + row * rowBytes, count: Self.width * 4))
        }
        return pixels
    }

    private func makeSmallBuffer() -> CVPixelBuffer? {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(nil, Self.width, Self.height, kCVPixelFormatType_32BGRA, attributes, &small)
        return small
    }

    /// Same color space out as in: the server does the rest.
    private func transferSession(isHDR: Bool) -> VTPixelTransferSession? {
        if let transferSession, transferIsHDR == isHDR {
            return transferSession
        }
        var session: VTPixelTransferSession?
        guard VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session) == noErr,
              let session
        else { return nil }
        VTSessionSetProperty(
            session,
            key: kVTPixelTransferPropertyKey_DestinationColorPrimaries,
            value: isHDR ? kCVImageBufferColorPrimaries_ITU_R_2020 : kCVImageBufferColorPrimaries_ITU_R_709_2
        )
        VTSessionSetProperty(
            session,
            key: kVTPixelTransferPropertyKey_DestinationTransferFunction,
            value: isHDR ? kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ : kCVImageBufferTransferFunction_ITU_R_709_2
        )
        // The average of all pixels, not single ones picked out: those would flicker.
        VTSessionSetProperty(
            session,
            key: kVTPixelTransferPropertyKey_DownsamplingMode,
            value: kVTDownsamplingMode_Average
        )
        transferSession = session
        transferIsHDR = isHDR
        return session
    }

    private func send(_ pixels: Data, to endpoint: URL) {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        session.uploadTask(with: request, from: pixels) { [self] data, response, error in
            guard error == nil, (response as? HTTPURLResponse)?.statusCode == 200 else {
                colorShareLog.debug("Colors not delivered: \(error?.localizedDescription ?? "HTTP error", privacy: .public)")
                finish(interval: Self.failureInterval)
                return
            }
            finish(interval: Self.requestedInterval(in: data) ?? Self.failureInterval)
        }.resume()
    }

    private func finish(interval: TimeInterval) {
        state.withLock { state in
            state.isSending = false
            state.interval = interval
        }
    }

    static func requestedInterval(in data: Data?) -> TimeInterval? {
        guard let data,
              let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let every = reply["every"] as? Double
        else { return nil }
        return min(max(every, intervalRange.lowerBound), intervalRange.upperBound)
    }

    private static var now: TimeInterval {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }
}
