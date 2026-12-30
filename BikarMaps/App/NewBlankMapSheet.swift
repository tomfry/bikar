import SwiftUI
import BikarCore
import BikarEngine

/// New Blank Map: what `bikar map new` makes (a loop through the country with a climb and a sprint, checking out as it
/// is), with your name for it, the country it runs through and a look. Calls `onCreate` with the new map's folder in the
/// library once it's written.
struct NewBlankMapSheet: View {
    let onCreate: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library

    @State private var name = ""
    @State private var country = BlankMap.Country.all[0]
    @State private var look = LookPreset.all[0]
    @State private var failure: String?
    @FocusState private var nameFocused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameProblem: String? { trimmed.isEmpty ? nil : MapText.problem(trimmed, .title) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("New Blank Map").font(.title2.weight(.semibold))
                Text("A loop to start from, in the country and the look you choose.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 14)
            Divider()
            HStack(alignment: .top, spacing: 24) {
                BlankMapPreview(country: country, look: look)
                    .frame(width: 236, height: 300)
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Name").font(.headline)
                        TextField("Name", text: $name, prompt: Text("Ember Loop"))
                            .textFieldStyle(.roundedBorder)
                            .focused($nameFocused)
                            .onSubmit(create)
                        Group {
                            if let nameProblem {
                                Label(nameProblem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            } else {
                                Text(trimmed.isEmpty ? "Saved in \(Library.displayPath(Library.folder.path))"
                                                     : "Saved in \(Library.displayPath(library.newFolder(for: trimmed).path))")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption).lineLimit(1).truncationMode(.middle)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Country").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
                            ForEach(BlankMap.Country.all) { c in
                                PickChip(title: c.name, symbol: c.symbol, colour: c.colour, selected: c == country) { country = c }
                                    .help(c.summary)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Look").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
                            ForEach(LookPreset.all) { p in
                                PickChip(title: p.name, symbol: p.symbol, colour: p.swatch[0], to: p.swatch[1], selected: p == look) { look = p }
                                    .help(p.summary)
                            }
                        }
                    }
                }
            }
            .padding(24)

            Divider()
            HStack {
                Text("A \(BlankMap.lapText) loop with a climb and a sprint. Change anything in Plan and Look.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if let failure { Text(failure).font(.callout).foregroundStyle(.red).lineLimit(2) }
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty || nameProblem != nil)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(width: 780)
        .onAppear {
            nameFocused = true
            // For screenshots and checks: `-maps-new-name <name>`, `-maps-new-country <id>`, `-maps-new-look <id>` fill
            // the sheet in, and `-maps-new-create YES` makes the map at once.
            let d = UserDefaults.standard
            if let n = d.string(forKey: "maps-new-name") { name = n }
            if let c = d.string(forKey: "maps-new-country").flatMap({ id in BlankMap.Country.all.first { $0.id == id } }) { country = c }
            if let l = d.string(forKey: "maps-new-look").flatMap(LookPreset.named) { look = l }
            if d.bool(forKey: "maps-new-create") { create() }
        }
    }

    private func create() {
        guard !trimmed.isEmpty, nameProblem == nil else { return }
        do {
            let folder = library.newFolder(for: trimmed)
            let wad = try BlankMap.make(name: trimmed, id: folder.lastPathComponent, author: StudioSettings.authorName,
                                        country: country, look: look)
            try wad.writeFolder(folder)
            onCreate(folder)
        } catch {
            failure = "\(error)"
        }
    }
}

/// A choice in a grid: a symbol on a colour and a name.
private struct PickChip: View {
    let title: String
    let symbol: String
    let colour: UInt32
    /// A second colour, for a gradient (a look's sky).
    var to: UInt32? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .background(LinearGradient(colors: [Color(hex: colour), Color(hex: to ?? colour)], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 6))
                Text(title).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.16) : Color(uiColor: .secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What the new map will look like: its sky, its country and its loop.
private struct BlankMapPreview: View {
    let country: BlankMap.Country
    let look: LookPreset

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Color(hex: look.swatch[0]), Color(hex: look.swatch[1])], startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
            ZStack {
                LinearGradient(colors: [Color(hex: country.colour).mix(look.swatch[2], 0.35), Color(hex: country.colour)],
                               startPoint: .top, endPoint: .bottom)
                LibraryRouteShape(points: BlankMap.points)
                    .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .padding(26)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.1)))
        .overlay(alignment: .bottomLeading) {
            Label(country.name, systemImage: country.symbol)
                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.35), in: Capsule())
                .padding(10)
        }
        .overlay(alignment: .topLeading) {
            Label(look.name, systemImage: look.symbol)
                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.35), in: Capsule())
                .padding(10)
        }
        .accessibilityElement(children: .combine)
    }
}

private extension Color {
    /// This colour mixed `amount` of the way to `hex`.
    func mix(_ hex: UInt32, _ amount: Double) -> Color {
        let a = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, al: CGFloat = 0
        a.getRed(&r, green: &g, blue: &b, alpha: &al)
        let r2 = Double((hex >> 16) & 0xFF) / 255, g2 = Double((hex >> 8) & 0xFF) / 255, b2 = Double(hex & 0xFF) / 255
        return Color(.sRGB, red: r + (r2 - r) * amount, green: g + (g2 - g) * amount, blue: b + (b2 - b) * amount)
    }
}

/// A blank map: `MapTemplate`'s loop, named, in the country and look you chose.
enum BlankMap {
    /// The country a blank map runs through: its region's biome and feel.
    struct Country: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let symbol: String
        let biome: String
        let flavour: String?
        let colour: UInt32
        let summary: String

        static let all: [Country] = [
            Country(id: "countryside", name: "Countryside", symbol: "leaf", biome: "village", flavour: "mediterranean", colour: 0x7BAF4F,
                    summary: "Vineyards, olive groves, cypresses and stone villages"),
            Country(id: "green", name: "Green fields", symbol: "tree", biome: "village", flavour: "temperate", colour: 0x5E9E45,
                    summary: "Hedges, oaks, wheat and farms"),
            Country(id: "coast", name: "Coast", symbol: "water.waves", biome: "coast", flavour: nil, colour: 0x3FA7C9,
                    summary: "Beaches, harbours and the sea"),
            Country(id: "forest", name: "Forest", symbol: "tree.fill", biome: "forest", flavour: "temperate", colour: 0x3E7D3A,
                    summary: "Deep woods"),
            Country(id: "alpine", name: "Mountains", symbol: "mountain.2", biome: "alpine", flavour: "alpine", colour: 0x6F8F5E,
                    summary: "Pastures, firs and timber chalets"),
            Country(id: "snow", name: "Snow", symbol: "snowflake", biome: "snow", flavour: "alpine", colour: 0xBFD3E6,
                    summary: "Snowfields and frozen peaks"),
            Country(id: "desert", name: "Desert", symbol: "sun.dust", biome: "desert", flavour: nil, colour: 0xD9A55B,
                    summary: "Dunes, mesas and cactus"),
            Country(id: "city", name: "City", symbol: "building.2", biome: "city", flavour: nil, colour: 0x8A8F99,
                    summary: "Blocks and streets"),
            Country(id: "grid", name: "Neon grid", symbol: "square.grid.3x3.fill", biome: "grid", flavour: nil, colour: 0x6A2BD0,
                    summary: "A glowing grid world"),
            Country(id: "mars", name: "Mars", symbol: "globe.americas.fill", biome: "mars", flavour: nil, colour: 0xC0562E,
                    summary: "Red dust and craters"),
        ]
    }

    /// The template's loop (the same oval `MapTemplate` draws).
    static let points: [SIMD2<Double>] = (0..<12).map { k in
        let a = Double(k) / 12 * 2 * .pi
        return SIMD2((520 * cos(a)).rounded(), (340 * sin(a)).rounded())
    }

    /// The template's lap, as words.
    static let lapText: String = {
        guard let wad = try? MapTemplate.make(id: "probe"), let d = wad.files[MapWad.mapEntry] else { return "short" }
        var w: [MapIssue] = []
        guard let f = try? MapFile(data: d, warnings: &w), let r = f.routes.first else { return "short" }
        let km = r.legs.reduce(0) { $0 + $1.length } / 1000
        return String(format: "%.1f km", km)
    }()

    /// The map's files: map.json (named, with your name as its author and its region in `country`) and theme.json
    /// (the look).
    static func make(name: String, id: String, author: String, country: Country, look: LookPreset) throws -> MapWad {
        var wad = try MapTemplate.make(id: id)
        guard case .object(var o)? = wad.files[MapWad.mapEntry].flatMap({ try? JSONValue.parse($0) }) else {
            throw MapWadError("The template's map.json didn't read")
        }
        o["name"] = .string(name)
        if case .array(var routes)? = o["routes"], case .object(var r)? = routes.first {
            r["name"] = .string(name)
            routes[0] = .object(r)
            o["routes"] = .array(routes)
        }
        var a: [String: JSONValue] = [:]
        if case .object(let had)? = o["author"] { a = had }
        a["name"] = .string(author)
        o["author"] = .object(a)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        o["created"] = .string(f.string(from: Date()))
        if case .object(var world)? = o["world"], case .array(var regions)? = world["regions"], case .object(var region)? = regions.first {
            region["name"] = .string(country.name)
            region["biome"] = .string(country.biome)
            region["flavour"] = country.flavour.map { .string($0) }
            regions[0] = .object(region)
            world["regions"] = .array(regions)
            o["world"] = .object(world)
        }
        var files = wad.files
        files[MapWad.mapEntry] = JSONValue.object(o).prettyData
        let theme = files["theme.json"].flatMap { try? JSONValue.parse($0) }
        files["theme.json"] = look.applied(to: theme).prettyData
        wad = MapWad(files: files)
        let report = MapValidation.check(wad: wad)
        if let e = report.issues.first(where: \.isError) { throw MapWadError("The new map doesn't check out: \(e)") }
        return wad
    }
}
