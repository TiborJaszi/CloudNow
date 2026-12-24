import Foundation

/// What to open at launch, for the screenshots CI takes: `-screen movement -play overhead`.
enum LaunchOption {
    static var screen: String? { UserDefaults.standard.string(forKey: "screen") }
    /// A move, a format or the number of a guided step, depending on the screen.
    static var play: String? { UserDefaults.standard.string(forKey: "play") }
}
