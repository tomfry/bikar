import Foundation

/// Riders together on the road: a break, the bunch, a chase, the dropped.
struct RoadGroup: Identifiable {
    var id: String { riders.first?.key ?? name }
    var name: String
    /// Front first.
    var riders: [RiderRow]
    /// Where its front rider is (race metres, or lap metres for free riders).
    var front: Double
    /// Seconds behind the group in front (front to front), and behind the front of the race.
    var behind: Double?
    var behindLeaders: Double
    var speedKph: Double
    var wkg: Double
    /// Out in front of a bigger group.
    var isBreak = false
}

enum RoadGroups {
    /// A gap of this long (at the speed of the rider behind) splits the road into groups, as a bike race's timing
    /// does (two seconds, or the eight-metre length of a couple of bikes if they're crawling).
    static let gapSeconds = 2.0
    static let minGap = 8.0

    /// `rows` in groups, front first. In a race their places come from race progress; free riders, going round
    /// and round, from where they are on the lap (`circular` is the lap's length), with the front after the
    /// biggest empty stretch of road. Riders who've finished, are out or are waiting in the pen aren't on the road.
    static func make(_ rows: [RiderRow], circular lapLength: Double?) -> [RoadGroup] {
        let live = rows.filter { !$0.flags.contains(.finished) && !$0.flags.contains(.eliminated) && !$0.flags.contains(.inPen) }
        guard !live.isEmpty else { return [] }
        typealias Placed = (r: RiderRow, at: Double)
        var placed: [Placed]
        if let L = lapLength, L > 0 {
            let sorted: [Placed] = live.map { (r: $0, at: $0.lapPos.truncatingRemainder(dividingBy: L)) }.sorted { $0.at > $1.at }
            // The emptiest stretch: between two riders, or round the line from the last back to the first.
            var cut = sorted.count - 1
            var widest = sorted[sorted.count - 1].at + L - sorted[0].at
            for i in 0..<(sorted.count - 1) where sorted[i].at - sorted[i + 1].at > widest {
                widest = sorted[i].at - sorted[i + 1].at
                cut = i
            }
            if cut == sorted.count - 1 {
                placed = sorted
            } else {
                // Those after the gap are a lap further on.
                let ahead: [Placed] = sorted[(cut + 1)...].map { (r: $0.r, at: $0.at + L) }
                placed = ahead + Array(sorted[...cut])
            }
        } else {
            placed = live.map { (r: $0, at: $0.progressKm * 1000) }.sorted { $0.at > $1.at }
        }
        var groups: [[Placed]] = []
        for p in placed {
            if let last = groups.last?.last {
                let gap = last.at - p.at
                let speed = max(p.r.speedKph / 3.6, 3)
                if gap > minGap, gap / speed > gapSeconds { groups.append([p]) } else { groups[groups.count - 1].append(p) }
            } else {
                groups.append([p])
            }
        }
        let leaders = groups[0][0].at
        var out: [RoadGroup] = []
        for (i, g) in groups.enumerated() {
            let rs = g.map { $0.r }
            let speed = rs.reduce(0.0) { $0 + $1.speedKph } / Double(rs.count)
            let wkg = rs.reduce(0.0) { $0 + $1.wkg } / Double(rs.count)
            let ms = max(speed / 3.6, 3)
            let behind: Double? = i == 0 ? nil : (groups[i - 1][0].at - g[0].at) / ms
            out.append(RoadGroup(name: "", riders: rs, front: g[0].at, behind: behind, behindLeaders: (leaders - g[0].at) / ms,
                                 speedKph: speed, wkg: wkg))
        }
        name(&out, race: lapLength == nil)
        return out
    }

    /// Names them as a race commentator would (the biggest group is the bunch; ahead of it a break or a chase, behind
    /// it the dropped), or for free riders by size.
    private static func name(_ gs: inout [RoadGroup], race: Bool) {
        // The bunch: the biggest group, the one further up the road if two are the same size.
        guard let most = gs.map(\.riders.count).max(), let biggest = gs.firstIndex(where: { $0.riders.count == most }) else { return }
        for i in gs.indices {
            let n = gs[i].riders.count
            if !race {
                gs[i].name = n == 1 ? "Solo" : (i == biggest && gs.count > 1 && n > 2 ? "The bunch" : (n == 2 ? "Pair" : "Group of \(n)"))
                continue
            }
            if gs.count == 1 {
                gs[i].name = n == 1 ? "Alone" : "All together"
            } else if i == 0, i != biggest {
                gs[i].name = n == 1 ? "Solo leader" : "Breakaway"
                gs[i].isBreak = true
            } else if i == biggest {
                gs[i].name = i == 0 ? "Front group" : "Peloton"
            } else if i < biggest {
                gs[i].name = n == 1 ? "Chaser" : "Chase"
            } else if gs[i].speedKph > gs[i - 1].speedKph + 1.5 {
                // Behind the bunch but coming up on it (a late starter in a chase, or a rider back from a puncture).
                gs[i].name = n == 1 ? "Chaser" : "Chase"
            } else {
                gs[i].name = n == 1 ? "Dropped" : (n >= 4 ? "Grupetto" : "Dropped")
            }
        }
    }
}
