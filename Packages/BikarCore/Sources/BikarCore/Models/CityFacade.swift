import Foundation

extension CityKit {
    /// How a wall's storeys are drawn (city-kit.json's `facades`, by name): one bay of one storey, laid out in shares of
    /// it, that the engine draws into a sheet of `cells` × `cells` bays (each its own colours, each lit or dark at night)
    /// and repeats along the walls. A curtain wall is a pane between thin mullions over a spandrel, a ribbon window a
    /// strip from side to side, a shop front its riser, glass, pilasters and fascia, a terrace's ground floor a door
    /// beside a window. A style names the one its walls wear (`facade`), those of its ground floors (`ground`) and that of
    /// its houses' fronts (`front`); without one, a wall has the world's own sash windows.
    public struct Facade: Sendable, Equatable {
        /// A rectangle of the bay in one of its colours: drawn in the order given, over the wall and what came before.
        public struct Part: Sendable, Equatable {
            /// Left, top, right, bottom, in shares of the bay from its top left.
            public var at: SIMD4<Double>
            /// Each bay takes one of them; with `foot`, it runs down to that.
            public var colors: [UInt32]
            public var foot: UInt32?
            /// Glass: it takes the sky, and some of it is lit at night.
            public var glass: Bool
            /// Upright and level glazing bars across it, evenly spaced, in the colour `bar`.
            public var bars: SIMD2<Int>
            public var bar: UInt32
            /// Its colours as they're given, whatever the building's (glass, painted frames, doors): in a facade that's times it.
            public var own = false
            /// Behind the glass before it (goods, curtains, people): that glass's bars are drawn over it, and a lit room
            /// shows it in its own colour.
            public var inside = false
            /// So many of it across and up in place of one, `gap` of each one's share left clear, each in a colour of its own
            /// and up to `uneven` shorter than the next, standing on its foot.
            public var grid = SIMD2<Int>(1, 1)
            public var gap = 0.0
            public var uneven = 0.0
            /// An ellipse.
            public var round = false
            /// The share of the bays that have it.
            public var share = 1.0
            /// Parts with the same key come and go together, and take the same one of as many colours; its place in the list
            /// without one.
            public var key: Int?
            /// The picture's rows that have it, from the first to the last; nil for all of them.
            public var rows: ClosedRange<Int>?
            /// Its top is a round arch, this share of its height.
            public var arch = 0.0
        }

        /// One of the kinds of storey a picture has (`kinds`): the rows it's on, and the box round its windows in the bay (left,
        /// head, right, sill, as a part's `at`), for the sills and hoods that stand out from the wall there.
        public struct Kind: Sendable, Equatable {
            public var name: String
            public var rows: ClosedRange<Int>
            public var at: SIMD4<Double>
        }

        /// How wide a bay is and how high a storey, in metres (each wall takes a whole number of bays).
        public var bay: Double
        public var storey: Double
        /// How many bays and storeys the sheet has each way, and its side in pixels.
        public var cells: Int
        public var pixels: Int
        /// The sheet's side by day on the graphics levels with the finer shading; `pixels` without one.
        public var fine: Int?
        /// How far its glass stands back in the wall (metres), for the sun's shade across it.
        public var depth: Double
        /// In its own colours, rather than times the building's.
        public var own: Bool
        /// The wall round the parts, laid in blocks (`courses`: how many across a bay and up a storey), each one of these.
        public var wall: [UInt32]
        public var courses: SIMD2<Int>
        public var parts: [Part]
        /// How much of the sky its glass takes, seen square on (0–1; more at a low angle).
        public var reflect: Double
        /// The colours of its lit rooms, and the share of its bays lit at night.
        public var lights: [UInt32]
        public var lit: Double
        /// How much of its lit rooms' light shows by day (a shop's lamps are on at noon).
        public var day: Double
        /// The middle of its door across the bay, where a front garden's wall has its gate; nil without one.
        public var door: Double?
        /// The painted board over a shop front's glass, its top and bottom in shares of the storey from its top: a named
        /// shop's own sign covers it. Nil without one.
        public var sign: SIMD2<Double>?
        /// A picture of the bays in place of the drawn ones (the map's `textures/<picture>`, `cells` × `cells` of them as
        /// they're seen from the street), and the same bays lit at night, black where nothing is. The `parts` then only say
        /// where its glass is.
        public var picture: String?
        public var night: String?
        /// The picture's greys are the wall, in the building's colour; whatever has a colour in it is in its own.
        public var greys = false
        /// What each of the picture's bays has besides, in rows from its top left: one for every bay, or none.
        public var shops: [Shop] = []
        /// The picture's rows by the kind of windows they have, the usual kind first: a wall takes its storeys from them one
        /// kind at a time. Empty where every row is alike.
        public var kinds: [Kind] = []

        /// One bay's shop: where its door is, its awning's two colours, and what stands on the pavement by its window.
        public struct Shop: Sendable, Equatable {
            /// The middle of its door across the bay, as it's seen from the street (0–1).
            public var door: Double
            public var awning: [UInt32]
            /// One of the kit's `parts`.
            public var outside: String?
            /// What it sells, for the kit's `zones`.
            public var trade: String?
            /// The base's neon sign it lights over its board (a row of `neon-signs.png`), in a kit with zones.
            public var neon: Int?
        }

        /// The most facades a kit has, and parts one has.
        public static let most = 20, mostParts = 64, mostPanes = 16, mostPanesARow = 6
        /// The most things one part's `grid` has.
        static let mostGrid = 96

        static func read(_ v: JSONValue, _ path: String) throws -> Facade {
            var f = try JSONFields(v, path)
            func number(_ f: inout JSONFields, _ key: String, _ range: ClosedRange<Double>, default d: Double? = nil) throws -> Double {
                let n: Double
                if let d { n = try f.number(key, default: d) } else { n = try f.number(key) }
                guard range.contains(n) else { throw MapDecodeError(path: f.at(key), message: "\(range.lowerBound)–\(range.upperBound)") }
                return n
            }
            func colours(_ v: JSONValue, _ path: String) throws -> [UInt32] {
                let list = try JSONValue.list(v, path, VillageBook.hex)
                guard (1...16).contains(list.count) else { throw MapDecodeError(path: path, message: "1–16 colours") }
                return list
            }
            func box(_ v: JSONValue, _ path: String) throws -> SIMD4<Double> {
                let at = try JSONValue.list(v, path, JSONValue.number)
                guard at.count == 4, at.allSatisfy({ (0...1).contains($0) }), at[0] < at[2], at[1] < at[3] else {
                    throw MapDecodeError(path: path, message: "left, top, right and bottom, in shares of the bay (0–1)")
                }
                return SIMD4(at[0], at[1], at[2], at[3])
            }
            func rows(_ v: JSONValue, _ path: String, _ cells: Int) throws -> ClosedRange<Int> {
                let n = try JSONValue.list(v, path, JSONValue.integer)
                guard let a = n.first, let b = n.last, n.count <= 2, a <= b, a >= 0, b < cells else { throw MapDecodeError(path: path, message: "a row, or the first and last, 0–\(cells - 1)") }
                return a...b
            }
            func pair(_ v: JSONValue?, _ path: String, _ most: Int) throws -> SIMD2<Int> {
                guard let v else { return .zero }
                let n = try JSONValue.list(v, path, JSONValue.integer)
                guard n.count == 2, n.allSatisfy({ (0...most).contains($0) }) else { throw MapDecodeError(path: path, message: "two whole numbers, 0–\(most)") }
                return SIMD2(n[0], n[1])
            }
            let cells = try f.optInteger("cells") ?? 16, pixels = try f.optInteger("pixels") ?? 512
            guard [2, 4, 8, 16].contains(cells) else { throw MapDecodeError(path: f.at("cells"), message: "2, 4, 8 or 16") }
            guard [128, 256, 512, 1024].contains(pixels) else { throw MapDecodeError(path: f.at("pixels"), message: "128, 256, 512 or 1024") }
            let fine = try f.optInteger("fine")
            if let fine, !([256, 512, 1024].contains(fine) && fine >= pixels) { throw MapDecodeError(path: f.at("fine"), message: "256, 512 or 1024, and no smaller than its pixels") }
            let depth = try number(&f, "depth", 0...1, default: 0.12)
            let bay = try number(&f, "bay", 0.5...20), storey = try number(&f, "storey", 1.5...12)
            let own = try f.bool("own", default: false)
            let wall = try colours(f.need("wall"), f.at("wall"))
            let courses = try pair(f.value("courses"), f.at("courses"), 32)
            let parts = try f.optList("parts") { v, path in
                var p = try JSONFields(v, path)
                var out = Part(at: try box(p.need("at"), p.at("at")), colors: try colours(p.need("colors"), p.at("colors")),
                               foot: try p.value("foot").map { try VillageBook.hex($0, p.at("foot")) }, glass: try p.bool("glass", default: false),
                               bars: try pair(p.value("bars"), p.at("bars"), 8), bar: try p.value("bar").map { try VillageBook.hex($0, p.at("bar")) } ?? wall[0])
                out.own = try p.bool("own", default: false)
                out.inside = try p.bool("inside", default: false)
                out.round = try p.bool("round", default: false)
                if let grid = p.value("grid") {
                    out.grid = try pair(grid, p.at("grid"), 32)
                    guard out.grid.x > 0, out.grid.y > 0, out.grid.x * out.grid.y <= mostGrid else { throw MapDecodeError(path: p.at("grid"), message: "how many across and up, \(mostGrid) at most in all") }
                }
                out.gap = try number(&p, "gap", 0...0.95, default: 0)
                out.uneven = try number(&p, "uneven", 0...0.95, default: 0)
                out.share = try number(&p, "share", 0...1, default: 1)
                out.key = try p.optInteger("key")
                if let key = out.key, !(0...999).contains(key) { throw MapDecodeError(path: p.at("key"), message: "0–999") }
                out.rows = try p.value("rows").map { try rows($0, p.at("rows"), cells) }
                out.arch = try number(&p, "arch", 0...1, default: 0)
                if let extra = p.unknownKeys().first {
                    throw MapDecodeError(path: p.at(extra), message: "isn't a field of a facade's part (at, colors, foot, glass, bars, bar, own, inside, grid, gap, uneven, round, share, key, rows, arch)")
                }
                return out
            }
            let panes = parts.filter(\.glass), most = (0..<cells).map { row in panes.count { $0.rows?.contains(row) ?? true } }.max() ?? 0
            guard parts.count <= mostParts, panes.count <= mostPanes, most <= mostPanesARow else {
                throw MapDecodeError(path: f.at("parts"), message: "\(mostParts) parts at most, \(mostPanes) of them glass, \(mostPanesARow) of those on a row")
            }
            let reflect = try number(&f, "reflect", 0...1, default: 0.085)
            let lights = try f.value("lights").map { try colours($0, f.at("lights")) } ?? []
            let lit = try number(&f, "lit", 0...1, default: 0.34)
            let day = try number(&f, "day", 0...1, default: 0)
            let door = try f.value("door").map { try JSONValue.number($0, f.at("door")) }
            if let door, !(0...1).contains(door) { throw MapDecodeError(path: f.at("door"), message: "0–1, across the bay") }
            let sign = try f.value("sign").map { v -> SIMD2<Double> in
                let n = try JSONValue.list(v, f.at("sign"), JSONValue.number)
                guard n.count == 2, n.allSatisfy({ (0...1).contains($0) }), n[0] < n[1] else {
                    throw MapDecodeError(path: f.at("sign"), message: "its top and bottom, in shares of the storey (0–1)")
                }
                return SIMD2(n[0], n[1])
            }
            let picture = try f.optString("picture"), night = try f.optString("night")
            if night != nil, picture == nil { throw MapDecodeError(path: f.at("night"), message: "needs a `picture` it's the night of") }
            let greys = try f.bool("greys", default: false)
            if greys, picture == nil { throw MapDecodeError(path: f.at("greys"), message: "needs a `picture` whose greys they are") }
            let shops = try f.optList("shops") { v, path in
                var p = try JSONFields(v, path)
                let door = try number(&p, "door", 0...1), awning = try p.value("awning").map { try colours($0, p.at("awning")) } ?? []
                guard awning.isEmpty || awning.count == 2 else { throw MapDecodeError(path: p.at("awning"), message: "its two colours") }
                let shop = Shop(door: door, awning: awning, outside: try p.optString("outside"), trade: try p.optString("trade"), neon: try p.optInteger("neon"))
                if let t = shop.trade, !TownZones.isTrade(t) { throw MapDecodeError(path: p.at("trade"), message: "1–32 of a–z 0–9 -") }
                if let n = shop.neon, !(0...7).contains(n) { throw MapDecodeError(path: p.at("neon"), message: "0–7") }
                if let extra = p.unknownKeys().first { throw MapDecodeError(path: p.at(extra), message: "isn't a field of a shop (door, awning, outside, trade, neon)") }
                return shop
            }
            guard shops.isEmpty || (picture != nil && shops.count == cells * cells) else {
                throw MapDecodeError(path: f.at("shops"), message: "one for each bay of its `picture` (\(cells * cells))")
            }
            let kinds = try f.optList("kinds") { v, path in
                var p = try JSONFields(v, path)
                let kind = Kind(name: try p.string("name"), rows: try rows(p.need("rows"), p.at("rows"), cells), at: try box(p.need("at"), p.at("at")))
                if let extra = p.unknownKeys().first { throw MapDecodeError(path: p.at(extra), message: "isn't a field of a kind of storey (name, rows, at)") }
                return kind
            }
            guard kinds.isEmpty || picture != nil, Set(kinds.map(\.name)).count == kinds.count else {
                throw MapDecodeError(path: f.at("kinds"), message: "the kinds of storey its `picture` has, each named once")
            }
            if let extra = f.unknownKeys().first {
                throw MapDecodeError(path: f.at(extra), message: "isn't a field of a facade (bay, storey, cells, pixels, fine, depth, own, wall, courses, parts, reflect, lights, lit, day, door, sign, picture, night, greys, shops, kinds)")
            }
            return Facade(bay: bay, storey: storey, cells: cells, pixels: pixels, fine: fine, depth: depth, own: own, wall: wall, courses: courses, parts: parts,
                          reflect: reflect, lights: lights, lit: lit, day: day, door: door, sign: sign, picture: picture, night: night, greys: greys, shops: shops, kinds: kinds)
        }
    }
}
