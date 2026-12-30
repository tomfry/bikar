import SwiftUI
import simd
import BikarCore

/// Where a look form reads and writes: theme.json's top level, or one of its zones.
@MainActor
struct LookTarget {
    let draft: JSONDraft
    /// The path to the look's object in theme.json: empty for the top level, `zones[i]` for a zone.
    let base: [LookStep]

    var isZone: Bool { !base.isEmpty }
    var object: JSONValue { draft.value[base] ?? .object([:]) }
    func get(_ p: [LookStep]) -> JSONValue? { draft.value[base + p] }
    func set(_ p: [LookStep], _ v: JSONValue?, _ action: String) { draft.set(base + p, v, action) }

    func colour(_ p: [LookStep]) -> UInt32? { LookColour.parse(get(p)) }
    func number(_ p: [LookStep]) -> Double? { get(p)?.numberValue }
    func text(_ p: [LookStep]) -> String? { get(p)?.stringValue }
    func flag(_ p: [LookStep]) -> Bool? { get(p)?.boolValue }

    func setColour(_ p: [LookStep], _ what: String) -> (UInt32?) -> Void {
        { c in set(p, c.map { .string(MapColour.hex($0)) }, "Change \(what)") }
    }
    func setNumber(_ p: [LookStep], _ what: String) -> (Double?) -> Void {
        { x in set(p, x.map { .number($0) }, "Change \(what)") }
    }
    func setText(_ p: [LookStep], _ what: String) -> (String?) -> Void {
        { s in set(p, s.map { .string($0) }, "Change \(what)") }
    }
    func setFlag(_ p: [LookStep], _ what: String) -> (Bool?) -> Void {
        { b in set(p, b.map { .bool($0) }, "Change \(what)") }
    }
}

/// What the world draws: the time of day's own sky and light, with the theme (and a zone) laid over it, worked out as
/// the ride does (`SkyLook.sky`, `MapTheme.apply`, `Zone.apply`). Look shows these as the values a map leaves
/// to Bikar, and draws its quick preview from them.
enum LookAtmosphere {
    /// theme.json as the ride reads it (nil if it doesn't read: the check says why).
    @MainActor static func theme(_ v: JSONValue, project: MapProject) -> MapTheme? {
        MapTheme.read(v.canonicalData, textures: textureNames(project)).0
    }

    @MainActor static func textureNames(_ project: MapProject) -> Set<String> {
        Set(project.files.keys.compactMap { if case .texture(let n)? = MapWad.kind(of: $0) { n } else { nil } })
    }

    @MainActor static func isMars(_ project: MapProject) -> Bool {
        let regions = project.file?.world.regions ?? []
        return !regions.isEmpty && regions.allSatisfy { $0.biome == "mars" }
    }

    /// The time of day's own sky and light (the rider's choice shown as day, clear).
    static func base(_ t: MapTheme?, mars: Bool) -> Atmosphere {
        look(t, mars: mars).sky(t?.time ?? .day, t?.weather ?? .clear, azimuth: 0, snowy: false, mars: mars)
    }

    /// Real country's skies, or the arcade's (a map all of grid country counts as real here: its regions aren't asked).
    static func look(_ t: MapTheme?, mars: Bool) -> SkyLook { SkyLook(biomes: [], mars: mars, theme: t) }

    /// Outside every zone.
    static func outside(_ t: MapTheme?, mars: Bool) -> Atmosphere {
        var a = base(t, mars: mars)
        t?.apply(to: &a)
        look(t, mars: mars).below(&a)
        return a
    }

    /// Inside zone `i` (the zones before it on its route laid under it, as the ride lays them).
    static func inside(_ t: MapTheme?, zone i: Int, mars: Bool) -> Atmosphere {
        var a = outside(t, mars: mars)
        guard let t, t.zones.indices.contains(i) else { return a }
        t.zones[i].apply(to: &a)
        return a
    }

    static func degrees(_ r: Float) -> Double { Double(r) * 180 / .pi }
    static func sunHeight(_ a: Atmosphere) -> Double { degrees(asin(min(max(a.sunDir.y, -1), 1))) }
    static func sunFrom(_ a: Atmosphere) -> Double {
        var d = degrees(atan2(a.sunDir.x, -a.sunDir.z))
        if d < 0 { d += 360 }
        return d
    }
    static func fogFar(_ a: Atmosphere) -> Double { Double(3 / max(a.fogDensity, 1e-6) + a.fogNear) }
}

// MARK: - The form

/// Every field of a look (theme.json's top level, or a zone's): sky, sun, ambient light, fog, ground, road, water and
/// music, and at the top level the time of day, weather, pixel art, blocks, the map's plants and the kit you wear.
struct LookForm: View {
    let project: MapProject
    let target: LookTarget
    /// What's drawn where this look gives nothing.
    let inherited: Atmosphere
    /// The top level's ground and road, which a zone's leave as they are.
    var outsideTheme: MapTheme?
    let onAddTexture: () -> Void

    private var textures: [String] { LookAtmosphere.textureNames(project).sorted() }
    private var pixelArt: Bool { target.draft.value[["pixelArt"]]?.boolValue ?? false }
    private var inheritedNote: String { target.isZone ? "As outside the zone" : "From the country" }

    var body: some View {
        let t = target, a = inherited, note = inheritedNote
        if !t.isZone {
            Section("Time and weather") {
                LookChoiceRow(title: "Time of day", help: "A fixed time also stops the day moving on as you ride", value: t.text(["time"]).flatMap { $0 == "any" ? nil : $0 },
                          choices: TimeOfDay.allCases.map { ($0.rawValue, $0.rawValue.capitalized) }, none: "The rider chooses") { v in
                    t.set(["time"], v.map { .string($0) }, "Change Time of Day")
                }
                LookChoiceRow(title: "Weather", value: t.text(["weather"]).flatMap { $0 == "any" ? nil : $0 },
                          choices: [("clear", "Clear"), ("rain", "Rain")], none: "The rider chooses") { v in
                    t.set(["weather"], v.map { .string($0) }, "Change Weather")
                }
                Toggle(isOn: Binding(get: { pixelArt }, set: { t.set(["pixelArt"], $0 ? .bool(true) : nil, "Change Pixel Art") })) {
                    Text("Pixel art").help("The map's textures drawn with hard pixels close to, as in the 90s; still smooth far off")
                }
            }
        }
        Section {
            LookChoiceRow(title: "Music", help: "The generated soundtrack's mood", value: t.text(["music"]),
                      choices: MapTheme.Music.allCases.map { ($0.rawValue, $0.rawValue.capitalized) }, none: note == "From the country" ? "Bikar's own" : note) { v in
                t.set(["music"], v.map { .string($0) }, "Change Music")
            }
        }
        Section("Sky") {
            LookColourRow(title: "Top of the sky", value: t.colour(["sky", "zenith"]), inherited: LookColour.srgb(a.zenith), inheritedNote: note,
                      set: t.setColour(["sky", "zenith"], "Sky Colour"))
            LookColourRow(title: "Horizon", help: "With a fog colour too, the world fades into the fog and the sky into it just above the horizon",
                      value: t.colour(["sky", "horizon"]), inherited: LookColour.srgb(a.horizon), inheritedNote: note,
                      set: t.setColour(["sky", "horizon"], "Horizon Colour"))
            LookFlagRow(title: "Stars", help: "Off hides the stars", value: t.flag(["sky", "stars"]), inherited: a.stars > 0, set: t.setFlag(["sky", "stars"], "Stars"))
            LookTextureRow(title: "Sky picture", help: "A painted skyline round the horizon: one strip, its left edge north, running clockwise",
                       value: t.text(["sky", "texture"]), textures: textures, project: project, pixelArt: pixelArt,
                       set: t.setText(["sky", "texture"], "Sky Picture"), onAdd: onAddTexture)
            if t.get(["sky", "texture"]) != nil {
                LookNumberRow(title: "Picture's height", help: "Degrees above the horizon its top row reaches", value: t.number(["sky", "height"]), inherited: 20,
                          inheritedNote: "20°", range: 2...90, places: 0, unit: "°", set: t.setNumber(["sky", "height"], "Sky Picture Height"))
            }
        }
        Section(t.flag(["sky", "stars"]) == true || (t.text(["time"]) == "night" && !t.isZone) ? "Sun (at night, the moon)" : "Sun") {
            LookColourRow(title: "Colour", value: t.colour(["sun", "color"]), inherited: LookColour.srgbHue(a.sunColor), inheritedNote: note,
                      set: t.setColour(["sun", "color"], "Sun Colour"))
            LookNumberRow(title: "Strength", value: t.number(["sun", "strength"]), inherited: 1, inheritedNote: note, range: 0...2,
                      set: t.setNumber(["sun", "strength"], "Sun Strength"))
            LookNumberRow(title: "Height", help: "Degrees above the horizon", value: t.number(["sun", "height"]), inherited: lookRounded(LookAtmosphere.sunHeight(a), 0),
                      inheritedNote: note, range: 0...90, places: 0, unit: "°", set: t.setNumber(["sun", "height"], "Sun Height"))
            LookNumberRow(title: "Shines from", help: "Degrees clockwise from north (90 is east)", value: t.number(["sun", "from"]),
                      inherited: lookRounded(LookAtmosphere.sunFrom(a), 0), inheritedNote: note, range: 0...360, places: 0, unit: "°",
                      set: t.setNumber(["sun", "from"], "Sun Direction"))
            if !t.isZone {
                LookFlagRow(title: "Square", help: "Drawn square, for a world built of blocks", value: t.flag(["sun", "square"]), inherited: false,
                            set: t.setFlag(["sun", "square"], "Square Sun"))
            }
        }
        Section("Ambient light") {
            LookColourRow(title: "Colour", value: t.colour(["ambient", "color"]), inherited: LookColour.srgbHue(a.ambSky), inheritedNote: note,
                      set: t.setColour(["ambient", "color"], "Ambient Colour"))
            LookNumberRow(title: "Strength", value: t.number(["ambient", "strength"]), inherited: 1, inheritedNote: note, range: 0...2,
                      set: t.setNumber(["ambient", "strength"], "Ambient Strength"))
        }
        Section("Fog") {
            LookColourRow(title: "Colour", value: t.colour(["fog", "color"]), inherited: LookColour.srgb(a.fogColor ?? a.horizon), inheritedNote: note,
                      set: t.setColour(["fog", "color"], "Fog Colour"))
            LookNumberRow(title: "Clear air", help: "Metres of clear air before the fog begins", value: t.number(["fog", "near"]), inherited: Double(a.fogNear),
                      inheritedNote: note, range: 0...20_000, slider: 0...2_000, places: 0, unit: "m", set: t.setNumber(["fog", "near"], "Fog Start"))
            LookNumberRow(title: "Closed by", help: "Where the fog is all but closed", value: t.number(["fog", "far"]), inherited: lookRounded(LookAtmosphere.fogFar(a), -1),
                      inheritedNote: note, range: 20...50_000, slider: 100...12_000, places: 0, unit: "m", set: t.setNumber(["fog", "far"], "Fog Distance"))
        }
        Section("Ground") {
            LookColourRow(title: "Colour", help: "Tints the country's own colours; with a texture, the texture times this",
                      value: t.colour(["ground", "color"]), inherited: outsideTheme?.ground.color, inheritedNote: t.isZone ? note : "The country's own",
                      set: t.setColour(["ground", "color"], "Ground Colour"))
            LookTextureRow(title: "Texture", help: "The ground is this texture, one copy every ‘tile' metres, right up to the road",
                       value: t.text(["ground", "texture"]), textures: textures, project: project, pixelArt: pixelArt,
                       noneTitle: t.isZone ? "As outside" : "None (the country's own)", set: t.setText(["ground", "texture"], "Ground Texture"), onAdd: onAddTexture)
            LookNumberRow(title: "One copy every", value: t.number(["ground", "tile"]), inherited: outsideTheme?.ground.tile ?? 16, inheritedNote: t.isZone ? note : "16 m",
                      range: 0.25...1000, slider: 1...64, places: 2, unit: "m", set: t.setNumber(["ground", "tile"], "Ground Tile"))
            if !t.isZone { LookBlocksSection(project: project, target: t, textures: textures, pixelArt: pixelArt, onAddTexture: onAddTexture) }
        }
        Section("Road") {
            LookColourRow(title: "Colour", help: "The road's colour (instead of the country's tarmac); with a texture, the texture times this",
                      value: t.colour(["road", "color"]), inherited: outsideTheme?.road.color, inheritedNote: t.isZone ? note : "Tarmac",
                      set: t.setColour(["road", "color"], "Road Colour"))
            LookColourRow(title: "Edge line", help: "A line painted just inside each edge", value: t.colour(["road", "edge"]), inherited: outsideTheme?.road.edge,
                      inheritedNote: t.isZone ? note : "None", set: t.setColour(["road", "edge"], "Edge Line"))
            LookColourRow(title: "Glowing lines", help: "The strips along the road's edges; without it, they're the colour of the power zone you're riding in",
                      value: t.colour(["road", "lines"]), inherited: outsideTheme?.road.lines, inheritedNote: t.isZone ? note : "Your power zone's",
                      set: t.setColour(["road", "lines"], "Road Lines"))
            LookTextureRow(title: "Texture", help: "Laid across the road and along it, in place of the tarmac's grain and its centre line (the road is 10 m wide)",
                       value: t.text(["road", "texture"]), textures: textures, project: project, pixelArt: pixelArt,
                       noneTitle: t.isZone ? "As outside" : "None (tarmac)", set: t.setText(["road", "texture"], "Road Texture"), onAdd: onAddTexture)
            LookNumberRow(title: "One copy every", value: t.number(["road", "tile"]), inherited: outsideTheme?.road.tile ?? 8, inheritedNote: t.isZone ? note : "8 m",
                      range: 0.25...1000, slider: 1...32, places: 2, unit: "m", set: t.setNumber(["road", "tile"], "Road Tile"))
        }
        Section("Water") {
            LookColourRow(title: "Colour", help: "Lakes and rivers", value: t.colour(["water", "color"]), inherited: LookColour.srgb(a.water), inheritedNote: note,
                      set: t.setColour(["water", "color"], "Water Colour"))
            LookNumberRow(title: "Glow", help: "Above 0 the water shines (lava), and so does a model's falling water", value: t.number(["water", "glow"]),
                      inherited: Double(a.waterGlow), inheritedNote: note, range: 0...4, set: t.setNumber(["water", "glow"], "Water Glow"))
            if !t.isZone {
                LookNumberRow(title: "Flow", help: "How fast the surface moves: 1 is Bikar's own water", value: t.number(["water", "flow"]), inherited: 1,
                          inheritedNote: "Bikar's own", range: 0...4, set: t.setNumber(["water", "flow"], "Water Flow"))
            }
        }
        if !t.isZone {
            Section("Riders") {
                let skins = project.files.keys.compactMap { if case .skin(let n)? = MapWad.kind(of: $0) { n } else { nil } }.sorted()
                LookChoiceRow(title: "You wear", help: "Riders wear this skin on this map, unless they keep their own kit (Settings)",
                          value: t.text(["youWear"]), choices: skins.map { ($0, project.json("skins/\($0).json")?[["name"]]?.stringValue ?? $0) },
                          none: "Your own kit") { v in
                    t.set(["youWear"], v.map { .string($0) }, "Change Kit You Wear")
                }
                if skins.isEmpty { Text("Add a skin in Skins to dress riders on this map.").font(.caption).foregroundStyle(.secondary) }
            }
            LookPlantsSection(project: project, target: t)
        }
    }
}

/// theme.json's `ground.blocks`: the whole ground built of blocks.
private struct LookBlocksSection: View {
    let project: MapProject
    let target: LookTarget
    let textures: [String]
    let pixelArt: Bool
    let onAddTexture: () -> Void

    var body: some View {
        let t = target, on = t.get(["ground", "blocks"]) != nil
        Toggle(isOn: Binding(get: { on }, set: { t.set(["ground", "blocks"], $0 ? .object(["size": .number(4)]) : nil, $0 ? "Build Ground of Blocks" : "Smooth Ground") })) {
            Text("Built of blocks").help("Each square level, its sides upright down to its neighbours: hills rise in terraces you can count")
        }
        if on {
            let b: [LookStep] = ["ground", "blocks"]
            LookNumberRow(title: "Block size", value: t.number(b + ["size"]), inherited: 4, inheritedNote: "4 m", range: 2...32, places: 1, unit: "m",
                      set: t.setNumber(b + ["size"], "Block Size"))
            LookNumberRow(title: "Step", help: "Metres between steps as drawn (the world draws heights twice as tall): the block's size if left out",
                      value: t.number(b + ["step"]), inherited: t.number(b + ["size"]) ?? 4, inheritedNote: "A cube", range: 0.25...64, slider: 0.25...16, places: 2, unit: "m",
                      set: t.setNumber(b + ["step"], "Block Step"))
            LookTextureRow(title: "Sides", value: t.text(b + ["side"]), textures: textures, project: project, pixelArt: pixelArt, noneTitle: "The top's",
                       set: t.setText(b + ["side"], "Block Sides"), onAdd: onAddTexture)
            Toggle("Textures in their own colours", isOn: Binding(get: { t.flag(b + ["own"]) ?? false },
                                                                  set: { t.set(b + ["own"], $0 ? .bool(true) : nil, "Change Block Colours") }))
                .help("The textures are the blocks' colours (turf drawn green), each block a shade of the ground's colour")
            Toggle("Plants at their models' size", isOn: Binding(get: { t.flag(b + ["whole"]) ?? false },
                                                                 set: { t.set(b + ["whole"], $0 ? .bool(true) : nil, "Change Plants' Size") }))
                .help("The map's own plants all stand at their models' size, so trees modelled in blocks keep to the ground's grid")
            ForEach(["stone", "sand", "snow"], id: \.self) { kind in
                let k = b + [.key(kind)]
                LookTextureRow(title: kind.capitalized + " blocks",
                           help: kind == "stone" ? "On steep ground and down deep sides" : kind == "sand" ? "By the water" : "Above the snow line",
                           value: t.text(k + ["top"]), textures: textures, project: project, pixelArt: pixelArt, noneTitle: "None",
                           set: { v in t.set(k, v.map { .object(["top": .string($0)]) }, "Change \(kind.capitalized) Blocks") }, onAdd: onAddTexture)
                if t.get(k) != nil {
                    LookTextureRow(title: "  Sides", value: t.text(k + ["side"]), textures: textures, project: project, pixelArt: pixelArt, noneTitle: "The top's",
                               set: t.setText(k + ["side"], "Change \(kind.capitalized) Sides"), onAdd: onAddTexture)
                    if kind == "stone" {
                        LookNumberRow(title: "  Steeper than", help: "0 level, 1 sheer", value: t.number(k + ["steep"]), inherited: 0.5, inheritedNote: "0.5",
                                  range: 0...1, set: t.setNumber(k + ["steep"], "Stone Steepness"))
                        LookNumberRow(title: "  Sides below", help: "Metres under a block's top from which its sides are stone", value: t.number(k + ["deep"]),
                                  inherited: nil, inheritedNote: "Steep ground only", range: 0.5...200, slider: 0.5...40, places: 1, unit: "m",
                                  set: t.setNumber(k + ["deep"], "Stone Depth"))
                    }
                    if kind == "sand" {
                        LookNumberRow(title: "  Up to", help: "Metres over the water a block beside it can be and still be sand", value: t.number(k + ["above"]),
                                  inherited: 2, inheritedNote: "2 m", range: 0...20, places: 1, unit: "m", set: t.setNumber(k + ["above"], "Sand Height"))
                    }
                }
            }
        }
    }
}

/// theme.json's `plants`: the map's own models in place of Bikar's trees, plants and rocks, kind by kind.
private struct LookPlantsSection: View {
    let project: MapProject
    let target: LookTarget
    @State private var open = false

    var body: some View {
        let models = project.files.keys.compactMap { p -> String? in
            if case .model(let n, .near)? = MapWad.kind(of: p) { return n }
            return nil
        }.sorted()
        let changed = target.get(["plants"])?.objectValue?.count ?? 0
        Section {
            DisclosureGroup(isExpanded: $open) {
                ForEach(MapTheme.Plants.kinds, id: \.self) { kind in
                    let value = target.get(["plants", .key(kind)])?.stringValue
                    Picker(kind.replacingOccurrences(of: "-", with: " ").capitalized, selection: Binding(get: { value ?? "" }, set: { v in
                        target.set(["plants", .key(kind)], v.isEmpty ? nil : .string(v), "Change Plants")
                    })) {
                        Text("Bikar's own").tag("")
                        Text("None").tag("none")
                        ForEach(models, id: \.self) { Text($0).tag($0) }
                    }
                }
            } label: {
                Text(changed == 0 ? "Trees, plants and rocks: Bikar's own" : "Trees, plants and rocks: \(changed) changed")
                    .help("Bikar scatters trees, plants and rocks over the country: put the map's own models in their place, or none")
            }
        }
    }
}

// MARK: - The theme's editor

/// Look's Theme tab: presets along the top, the form, and the preview beside it.
struct LookThemeEditor: View {
    let project: MapProject
    let state: LookState
    @Environment(Studio.self) private var studio

    var body: some View {
        let draft = state.draft(project, "theme.json")
        let theme = LookAtmosphere.theme(draft.value, project: project)
        let mars = LookAtmosphere.isMars(project)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LookPresetStrip(draft: draft, zone: nil)
                    .disabled(!draft.canEdit)
                Divider()
                Form {
                    if project.isReadOnly || draft.parseError != nil {
                        Section { LookBanner(project: project, parseError: draft.parseError, file: "theme.json") }
                    }
                    Section { LookIssueList(project: project, prefixes: ["theme.json"]) }
                    LookForm(project: project, target: LookTarget(draft: draft, base: []), inherited: LookAtmosphere.base(theme, mars: mars),
                             onAddTexture: { state.tab = .textures; state.importing = true })
                        .disabled(!draft.canEdit)
                }
                .formStyle(.grouped)
            }
            .frame(minWidth: 400, maxWidth: .infinity)
            Divider()
            LookPreview(project: project, route: studio.routeID, lap: nil, theme: theme, zone: nil, mars: mars)
                .frame(minWidth: 290, idealWidth: 400, maxWidth: 540)
        }
        .onAppear {
            // For screenshots and checks: `-maps-look-preset <id>` lays a preset over the theme at launch.
            guard !Self.presetTaken, let id = UserDefaults.standard.string(forKey: "maps-look-preset"), let p = LookPreset.named(id) else { return }
            Self.presetTaken = true
            let draft = state.draft(project, "theme.json")
            draft.replace(LookPresetStrip.applying(p, to: draft.file), "Apply \(p.name)")
        }
    }

    private static var presetTaken = false
}

/// The presets: ready-made looks laid over the theme (or a zone), keeping its textures, zones and kit.
struct LookPresetStrip: View {
    let draft: JSONDraft
    /// The zone to apply them to, or nil for the whole map.
    let zone: Int?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text(zone == nil ? "Presets" : "Zone presets").font(.headline).foregroundStyle(.secondary)
                ForEach(LookPreset.all.filter { zone == nil || $0.id != "riders-choice" }) { p in
                    Button { apply(p) } label: {
                        HStack(spacing: 6) {
                            LookPresetSwatch(colours: p.swatch).frame(width: 30, height: 20)
                            Text(p.name)
                        }
                    }
                    .buttonStyle(.bordered)
                    .help(p.summary)
                }
                Button("Clear the Look", systemImage: "eraser") { clear() }
                    .buttonStyle(.bordered)
                    .help(zone == nil ? "Take every look field out: the country's own sky, light and fog" : "Take the zone's look out (its route, stretch, indoors and gate stay)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func apply(_ p: LookPreset) {
        if let zone {
            draft.update("Apply \(p.name) to Zone") { v in
                let z = v[["zones", .index(zone)]]
                v.set(["zones", .index(zone)], LookZonePresets.applying(p, to: z))
            }
        } else {
            draft.replace(LookPresetStrip.applying(p, to: draft.file), "Apply \(p.name)")
        }
    }

    /// A preset over the whole theme: Studio's `applied(to:)`, keeping the map's pixel art unless the preset says.
    static func applying(_ p: LookPreset, to theme: JSONValue?) -> JSONValue {
        var v = p.applied(to: theme)
        if p.theme["pixelArt"] == nil, let old = theme?[["pixelArt"]] { v.set(["pixelArt"], old) }
        return v
    }

    private func clear() {
        if let zone {
            draft.update("Clear Zone's Look") { v in
                let z = v[["zones", .index(zone)]]?.objectValue ?? [:]
                v.set(["zones", .index(zone)], .object(z.filter { LookZonePresets.kept.contains($0.key) }))
            }
        } else {
            draft.update("Clear the Look") { v in
                for k in ["time", "weather", "sun", "ambient", "fog", "water", "music", "pixelArt"] { v.set([.key(k)], nil) }
                v.set(["sky", "zenith"], nil); v.set(["sky", "horizon"], nil); v.set(["sky", "stars"], nil)
                for k in ["color", "edge", "lines"] { v.set(["road", .key(k)], nil); v.set(["ground", .key(k)], nil) }
            }
        }
    }
}

/// Presets laid over a zone: the look's fields a zone may give (no time of day, weather or pixel art, which are the
/// whole map's).
enum LookZonePresets {
    /// What a zone keeps when its look is cleared or replaced.
    static let kept: Set<String> = ["route", "from", "to", "blend", "indoors", "gate"]

    static func applying(_ p: LookPreset, to zone: JSONValue?) -> JSONValue {
        var o = zone?.objectValue ?? [:]
        for k in ["sun", "ambient", "fog", "water", "music"] { o[k] = nil }
        if var sky = o["sky"]?.objectValue { sky["zenith"] = nil; sky["horizon"] = nil; sky["stars"] = nil; o["sky"] = sky.isEmpty ? nil : .object(sky) }
        for k in ["ground", "road"] {
            if var s = o[k]?.objectValue { for f in ["color", "edge", "lines"] { s[f] = nil }; o[k] = s.isEmpty ? nil : .object(s) }
        }
        // A preset's time of day becomes the zone's sky and light, as the time's own would be.
        var look = p.theme.filter { !["time", "weather", "pixelArt"].contains($0.key) }
        if let time = p.theme["time"]?.stringValue.flatMap(TimeOfDay.init(rawValue:)) {
            let sky = LookAtmosphere.look(MapTheme.read(JSONValue.object(p.theme).canonicalData, textures: []).0, mars: false)
            var a = sky.sky(time, (p.theme["weather"]?.stringValue).flatMap(Weather.init(rawValue:)) ?? .clear, azimuth: 0, snowy: false, mars: false)
            var t = MapTheme()
            if let read = MapTheme.read(JSONValue.object(look).canonicalData, textures: []).0 { t = read }
            t.apply(to: &a)
            func merge(_ key: String, _ add: [String: JSONValue]) {
                var have = look[key]?.objectValue ?? [:]
                for (k, v) in add where have[k] == nil { have[k] = v }
                look[key] = .object(have)
            }
            merge("sky", ["zenith": .string(MapColour.hex(LookColour.srgb(a.zenith))), "horizon": .string(MapColour.hex(LookColour.srgb(a.horizon))),
                          "stars": .bool(a.stars > 0)])
            merge("sun", ["color": .string(MapColour.hex(LookColour.srgbHue(a.sunColor))), "height": .number(max(0, lookRounded(LookAtmosphere.sunHeight(a), 0))),
                          "from": .number(lookRounded(LookAtmosphere.sunFrom(a), 0))])
            merge("ambient", ["color": .string(MapColour.hex(LookColour.srgbHue(a.ambSky)))])
            merge("fog", ["far": .number(min(50_000, max(20, lookRounded(LookAtmosphere.fogFar(a), -1))))])
        }
        for (k, v) in look {
            if case .object(let add) = v, case .object(var have)? = o[k] {
                for (kk, vv) in add { have[kk] = vv }
                o[k] = .object(have)
            } else {
                o[k] = v
            }
        }
        return .object(o)
    }
}

/// A preset's three colours: the sky's top, its horizon and the ground.
struct LookPresetSwatch: View {
    let colours: [UInt32]
    var body: some View {
        let c = colours.map { Color(cgColor: LookColourRow.cg($0)) }
        VStack(spacing: 0) {
            LinearGradient(colors: [c[0], c[min(1, c.count - 1)]], startPoint: .top, endPoint: .bottom)
            c[min(2, c.count - 1)].frame(height: 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator))
    }
}
