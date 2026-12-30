import BikarCore

/// The design of a rider's bike frame: looks alone, never how they ride. Each is a part of the rider's models by name
/// (Tools/models/rider.py's `FRAMES`: `frame_aero`…), at every level of detail, with the saddle, bars, pedals and wheels in the
/// same places. As with the helmet, it's worked out from what every phone already knows of them, so nothing is sent or saved.
public enum BikeFrame: String, CaseIterable, Sendable {
    /// Deep tubes, the seatstays dropped low on the seat tube, the bar and stem in one: anyone's nothing's known about.
    case aero
    /// 1980s steel: slim round tubes, a level top tube, lugs in a second colour, a quill stem and a raked, chromed fork.
    case steel
    /// Light: a top tube sloping down to a short seat tube, with pencil stays meeting at its top.
    case climb
    /// A tall head tube, a bowed top tube and curved stays.
    case endurance

    /// How many in a hundred ride each, by the helmet, which goes with their racing (`HelmetShape`): climbers mostly the
    /// climber's, sprinters mostly aero, the rest a mix, and some of everyone on steel.
    private static func shares(_ helmet: HelmetShape) -> [(BikeFrame, Int)] {
        switch helmet {
        case .climb: [(.climb, 60), (.steel, 20), (.endurance, 15), (.aero, 5)]
        case .aero: [(.aero, 65), (.steel, 20), (.endurance, 10), (.climb, 5)]
        case .road, .round: [(.endurance, 40), (.steel, 30), (.aero, 15), (.climb, 15)]
        }
    }

    /// A rider's, from their ID and the helmet that goes with it: the same on every device and every launch.
    /// (The word after the ID spreads Bikar's own twelve evenly: three on each.)
    public static func of(id: String, helmet: HelmetShape) -> BikeFrame {
        var left = ("\(id) racer".hashValueStable >> 20) % 100
        for (frame, share) in shares(helmet) {
            if left < share { return frame }
            left -= share
        }
        return .aero
    }

    /// Whether a rider's tyres have tan sidewalls: about half of those on steel.
    public static func tanWalls(id: String, frame: BikeFrame) -> Bool { frame == .steel && ("\(id) tyres".hashValueStable >> 20) % 2 == 0 }
}

/// How a bike's painted, always in its rider's own colours (`RiderModel.paint` has what goes where).
public enum BikeLivery: String, CaseIterable, Sendable {
    /// The frame in the bike's colour, its top tube and fork in the jersey's: anyone's nothing's known about.
    case plain
    /// A long panel on the down tube, and a fork to match.
    case panel
    /// The down tube fading from the bike's colour to the kit's at the head.
    case fade
    /// Stripes round the tubes.
    case stripes
    /// The back end and the fork in the kit's colour.
    case rear
    /// The front end in it.
    case front

    /// A rider's, from their ID: any but the plain one.
    public static func of(id: String) -> BikeLivery {
        let all = allCases.dropFirst()
        return all[all.startIndex + ("\(id)-frameset".hashValueStable >> 20) % all.count]
    }
}

extension RiderLook {
    /// Puts them on the bike that goes with their ID and their helmet.
    public mutating func mount(id: String) {
        frame = .of(id: id, helmet: helmetShape)
        livery = .of(id: id)
        tanWalls = BikeFrame.tanWalls(id: id, frame: frame)
    }
}
