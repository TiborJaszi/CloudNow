/// A point in the listening room: x left-right, y back-front, both -1...1; z 0 ear level, 1 ceiling.
struct RoomPoint: Equatable {
    var x, y, z: Double
}

/// The twelve speakers of a 7.1.4 layout.
enum Speaker: String, CaseIterable, Identifiable {
    case frontLeft = "L", center = "C", frontRight = "R"
    case sideRight = "Rs", rearRight = "Rrs", rearLeft = "Lrs", sideLeft = "Ls"
    case subwoofer = "LFE"
    case topFrontLeft = "Ltf", topFrontRight = "Rtf", topRearRight = "Rtr", topRearLeft = "Ltr"

    var id: Self { self }

    static let earLevel: [Speaker] = [.frontLeft, .center, .frontRight, .sideRight, .rearRight, .rearLeft, .sideLeft, .subwoofer]
    static let ceiling: [Speaker] = [.topFrontLeft, .topFrontRight, .topRearRight, .topRearLeft]

    var isCeiling: Bool { Self.ceiling.contains(self) }

    var name: String {
        switch self {
        case .frontLeft: "Front left"
        case .center: "Center"
        case .frontRight: "Front right"
        case .sideRight: "Side right"
        case .rearRight: "Rear right"
        case .rearLeft: "Rear left"
        case .sideLeft: "Side left"
        case .subwoofer: "Subwoofer"
        case .topFrontLeft: "Top front left"
        case .topFrontRight: "Top front right"
        case .topRearRight: "Top rear right"
        case .topRearLeft: "Top rear left"
        }
    }

    var short: String {
        switch self {
        case .frontLeft: "L"
        case .center: "C"
        case .frontRight: "R"
        case .sideRight: "SR"
        case .rearRight: "RR"
        case .rearLeft: "RL"
        case .sideLeft: "SL"
        case .subwoofer: "SUB"
        case .topFrontLeft: "TFL"
        case .topFrontRight: "TFR"
        case .topRearRight: "TRR"
        case .topRearLeft: "TRL"
        }
    }

    /// Where a soundbar set puts it.
    var hint: String {
        switch self {
        case .frontLeft, .center, .frontRight: "From the soundbar, straight at you."
        case .sideLeft, .sideRight: "From beside you: the soundbar's side drivers and the rear speakers make it together."
        case .rearLeft, .rearRight: "From the rear speaker on that side."
        case .subwoofer: "A deep sweep, 35 to 80 Hz. You feel it more than hear it."
        case .topFrontLeft, .topFrontRight: "From the ceiling in front of you, bounced up by the soundbar."
        case .topRearLeft, .topRearRight: "From the ceiling behind you, bounced up by the rear speakers."
        }
    }

    var place: RoomPoint {
        switch self {
        case .frontLeft: RoomPoint(x: -0.85, y: 1, z: 0)
        case .center: RoomPoint(x: 0, y: 1, z: 0)
        case .frontRight: RoomPoint(x: 0.85, y: 1, z: 0)
        case .sideRight: RoomPoint(x: 1, y: 0, z: 0)
        case .rearRight: RoomPoint(x: 0.6, y: -1, z: 0)
        case .rearLeft: RoomPoint(x: -0.6, y: -1, z: 0)
        case .sideLeft: RoomPoint(x: -1, y: 0, z: 0)
        case .subwoofer: RoomPoint(x: 0.43, y: 1, z: 0)
        case .topFrontLeft: RoomPoint(x: -0.6, y: 0.7, z: 1)
        case .topFrontRight: RoomPoint(x: 0.6, y: 0.7, z: 1)
        case .topRearRight: RoomPoint(x: 0.6, y: -0.7, z: 1)
        case .topRearLeft: RoomPoint(x: -0.6, y: -0.7, z: 1)
        }
    }
}
