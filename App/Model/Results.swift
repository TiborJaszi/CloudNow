import Foundation
import Observation

/// What the user heard, kept on this Apple TV.
@MainActor @Observable final class Results {
    enum Mark: String, CaseIterable, Identifiable {
        case good, wrong, noise, silent
        var id: Self { self }

        var title: String {
            switch self {
            case .good: "Yes, all correct"
            case .wrong: "Plays, but wrong"
            case .noise: "Static"
            case .silent: "No sound"
            }
        }
    }

    private static let key = "results"
    private var marks: [String: String]

    init() { marks = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String] ?? [:] }

    subscript(id: String) -> Mark? {
        get { marks[id].flatMap(Mark.init) }
        set {
            marks[id] = newValue?.rawValue
            UserDefaults.standard.set(marks, forKey: Self.key)
        }
    }

    static func id(_ test: SoundTest, _ decoder: Decoder) -> String { "\(test.id)/\(decoder.rawValue)" }
}
