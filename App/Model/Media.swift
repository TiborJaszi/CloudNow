import Foundation

/// The test files in the app bundle and what `media.json` says about them.
enum Media {
    enum Signal: String, CaseIterable, Identifiable {
        case voice, noise
        var id: Self { self }
        var title: String { self == .voice ? "Voice" : "Noise" }
        var file: String { "\(rawValue)-714.mp4" }
    }

    struct Turn: Decodable {
        let speaker: String
        let start: Double
        let length: Double
    }

    struct Move: Decodable, Identifiable {
        let id: String
        let title: String
        let listen: String
        /// 20 positions a second: left-right, back-front (both -1...1), height (0 ear level, 1 ceiling).
        let path: [[Double]]

        var file: String { "move-\(id).mp4" }

        func position(at time: Double) -> RoomPoint? {
            guard !path.isEmpty else { return nil }
            let p = path[min(max(Int(time * 20), 0), path.count - 1)]
            return RoomPoint(x: p[0], y: p[1], z: p[2])
        }
    }

    struct Info: Decodable {
        var voice: [Turn] = []
        var noise: [Turn] = []
        var moves: [Move] = []

        func turns(_ signal: Signal) -> [Turn] { signal == .voice ? voice : noise }
    }

    static let info: Info = {
        guard let url = url("media.json"), let data = try? Data(contentsOf: url),
              let info = try? JSONDecoder().decode(Info.self, from: data) else { return Info() }
        return info
    }()

    static func url(_ path: String) -> URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Media/\(path)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
