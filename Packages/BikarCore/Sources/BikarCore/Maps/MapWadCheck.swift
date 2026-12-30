import Foundation
#if canImport(simd)
import simd
#endif

/// Checking a `.bikarwad` (format 2) all the way through, as `bikar map check` and the app do before using one.
extension MapValidation {
    /// A `.bikarwad`'s bytes: the zip, then everything in it.
    public static func check(wadData data: Data, limits: MapLimits = .standard, wadLimits: MapWadLimits = .standard,
                             maintainerKeys: [String] = ModerationBook.maintainerKeys, stop: MapCheckLimit = .none) -> MapReport {
        do {
            return check(wad: try MapWad.decode(data, limits: wadLimits), limits: limits, wadLimits: wadLimits, maintainerKeys: maintainerKeys, stop: stop)
        } catch {
            return MapReport(issues: [.error("", "\(error)")])
        }
    }

    /// A map's files: the layout and limits, map.json (format 2: the same as format 1's), its routes as every phone
    /// rides them, its signatures, theme.json, the skins and cast, the models (each read through the bounded OBJ
    /// reader for its triangles) and textures (their PNG headers, for their size), and every book beside them (props,
    /// scenes, roadside, villages, life, structures, landmarks, the city and sign kits, viewpoints, the drawn map), each
    /// read strictly and checked against what's in the map.
    ///
    /// `hash` is the map's ID where the caller has just worked it out from these files (it's a hash of every byte). `kept`
    /// is for a map this very build has checked in full before, with this ID: only what a ride needs of it is read
    /// (map.json and its routes, the signatures, the theme, the skins and the cast), and its models, pictures and books,
    /// which can't have changed, aren't gone through again. `stop` says when to give up.
    public static func check(wad: MapWad, limits: MapLimits = .standard, wadLimits: MapWadLimits = .standard,
                             maintainerKeys: [String] = ModerationBook.maintainerKeys, hash: Data? = nil, kept: Bool = false,
                             stop: MapCheckLimit = .none) -> MapReport {
        let hash = hash ?? wad.contentHash
        var report = MapReport(contentHash: hash)
        report.wad = wad
        var issues: [MapIssue] = []
        /// Whether the check has run out of time: it says so, and nothing after it counts.
        func stopped() -> Bool {
            guard stop.reached else { return false }
            issues.append(.error("", "the check took too long, so it was stopped"))
            report.stopped = true
            report.issues = issues
            return true
        }

        // The layout and sizes (a MapWad made from files directly hasn't been through the readers).
        let files = wad.files
        let paths = files.keys.sorted()
        if files.count > wadLimits.zip.files { issues.append(.error("", "the map has \(files.count) files; at most \(wadLimits.zip.files)")) }
        var total = 0
        for path in paths {
            if let p = MapWad.pathProblem(path) { issues.append(.error(path, p)); continue }
            let cap = path == MapWad.mapEntry ? wadLimits.zip.mapJSONBytes : wadLimits.zip.entryBytes
            if files[path]!.count > cap { issues.append(.error(path, "is \(files[path]!.count.formatted()) bytes; at most \(cap.formatted())")) }
            total += files[path]!.count
        }
        if total > wadLimits.zip.totalRawBytes { issues.append(.error("", "the files add up to \(total.formatted()) bytes; at most \(wadLimits.zip.totalRawBytes.formatted())")) }

        var models: [String: Set<MapWad.ModelLevel>] = [:]
        var textureNames = Set<String>(), skinNames = Set<String>(), sceneNames = Set<String>(), billboardNames = Set<String>()
        for path in paths {
            switch MapWad.kind(of: path) {
            case .model(let name, let level)?:
                models[name, default: []].insert(level)
            case .texture(let name)?: textureNames.insert(name)
            case .skin(let name)?: skinNames.insert(name)
            case .scene(let name)?: sceneNames.insert(name)
            case .billboard(let name)?: billboardNames.insert(name)
            default: break
            }
        }

        // map.json.
        guard let mapJSON = files[MapWad.mapEntry] else {
            issues.append(.error(MapWad.mapEntry, "is missing: every map has one, at the top of its folder (not inside another folder)"))
            report.issues = issues
            return report
        }
        let file: MapFile
        do {
            var warnings: [MapIssue] = []
            file = try MapFile(data: mapJSON, warnings: &warnings)
            issues += warnings
        } catch let e as MapDecodeError {
            issues.append(.error(e.path, e.message))
            report.issues = issues
            return report
        } catch {
            issues.append(.error(MapWad.mapEntry, "\(error)"))
            report.issues = issues
            return report
        }
        report.file = file
        report.canonical = file.canonicalData == mapJSON
        if file.format != MapWad.format {
            issues.append(.error("format", "a .bikarwad's map.json says \"format\": \(MapWad.format) (this one says \(file.format))"))
        }
        if !file.world.lumps.isEmpty {
            issues.append(.error("world.lumps", "format 2 maps don't carry data lumps (cities) yet: leave world.lumps out"))
        }
        if file.world.network != nil {
            issues.append(.warning("world.network", "road networks aren't drawn from map files yet; the routes' own roads are"))
        }
        if !file.world.villages.isEmpty {
            issues.append(.warning("world.villages", "villages are built on Bikar's own maps only so far; a map file's are checked but not built yet"))
        }
        if let t = file.world.terrain, t.base != 0 {
            issues.append(.warning("world.terrain.base", "this version doesn't raise the plain to a base height yet: the ground starts at the road's own height"))
        }

        // Signatures over the ID.
        let sigs: [MapPackage.Signature]
        do { sigs = try wad.signatures() } catch {
            issues.append(.error(MapWad.signaturesEntry, "\(error)"))
            sigs = []
        }
        let msg = MapPackage.signedMessage(for: hash)
        let good = sigs.filter { Identity.verify($0.signature, msg, key: $0.key) }
        for s in sigs where !good.contains(s) {
            issues.append(.error(MapWad.signaturesEntry, "the signature by \(Identity.shortID(s.key)) doesn't match this map: it was changed after it was signed"))
        }
        let authorKey = file.author.key.flatMap { Data(hex: $0) }
        if let authorKey, good.contains(where: { $0.key == authorKey }) {
            report.signedBy = authorKey
        } else {
            issues.append(.warning(authorKey == nil ? "author.key" : MapWad.signaturesEntry,
                                   "unsigned: fine for trying it on your own device; sign it (`bikar map sign`) before sharing"))
        }
        report.endorsedBy = good.map(\.key).filter { $0 != authorKey }
        report.checkedByBikar = good.contains { maintainerKeys.contains($0.key.hex) }

        // The map itself and its routes, as format 1 checks them (namespaced by this map's ID), its world's landmarks and
        // villages against its own books (landmarks.json and villages.json, each checked in full below).
        let book = files["landmarks.json"].map { try? LandmarkBook.read($0) }
        let landmarkKinds: Set<String>? = book == nil ? [] : book!.map { Set($0.landmarks.keys) }
        let setPieces = Set(book??.sites.map(\.kind) ?? [])
        let villageBook = files["villages.json"].map { try? VillageBook.read($0) }
        let villageKinds: Set<String>? = villageBook == nil ? [] : villageBook!.map { Set($0.kinds.keys) }
        let (mapIssues, routes) = validate(file, contentHash: hash, limits: limits, maintainerSigned: report.checkedByBikar,
                                           landmarkKinds: landmarkKinds, villageKinds: villageKinds, stop: stop)
        issues += mapIssues
        report.routes = routes
        if stopped() { return report }

        // theme.json.
        if let d = files["theme.json"] {
            let (theme, themeIssues) = MapTheme.read(d, textures: textureNames, routes: Set(file.routes.map(\.id)))
            report.theme = theme
            issues += themeIssues
        }

        // The ground's heights (heights.png, as world.terrain.base describes it; not where what it describes has been
        // refused already).
        let refused = mapIssues.contains { $0.isError && $0.path.hasPrefix("world.terrain.base") }
        let grounded = file.world.terrain?.grid
        if let base = grounded, !refused, !kept {
            if let d = files[HeightGrid.fileName] {
                do {
                    let grid = try HeightGrid(base, png: d)
                    var summary = MapReport.Heights(width: grid.width, height: grid.height, bytes: grid.bytes, cell: grid.cell)
                    // How far the grid is from each route's own road: beside the road the ground follows the road, and
                    // where the two differ the ground rises or falls to meet it (the bigger the gap, the longer the bank).
                    // (Not on a network's bridges and tunnels, which span the water with the sea bed far below.)
                    let spans = NearPoints((file.world.network?.roads ?? []).filter { $0.kind == "bridge" || $0.kind == "tunnel" }
                        .flatMap { $0.points.map { SIMD2($0.x, $0.y) } }, within: 30)
                    for r in routes {
                        let lap = r.lap, box = file.routes.first { $0.id == r.id }?.unitBox(in: file.world) ?? file.world.box
                        let h0 = lap.course.elevation(at: 0)
                        var u = 0.0, steps = 0
                        while u < 1 {
                            steps += 1
                            if steps % 256 == 0, stop.reached { break }
                            let m = box.origin + RouteDesign.point(lap.drawn, at: u) * box.size
                            let road = lap.design.startHeight + lap.course.elevation(at: u * lap.length) - h0
                            let gap = spans.near(m) ? 0 : abs(grid.height(atMetres: m) - road)
                            if gap > summary.roadGap { summary.roadGap = gap; summary.roadGapAt = "\(r.id) at \(Int(clamped: u * 100))%" }
                            u += 20 / max(lap.length, 20)
                        }
                    }
                    report.heights = summary
                    if summary.roadGap > 3 {
                        issues.append(.warning(HeightGrid.fileName, "is up to \(Int(clamped: summary.roadGap.rounded())) m from the road's own height (\(summary.roadGapAt)): "
                                               + "the ground beside the road rises or falls to meet it there"))
                    }
                } catch {
                    issues.append(.error(HeightGrid.fileName, "\(error)"))
                }
            } else {
                issues.append(.error("world.terrain.base", "describes a height grid, but heights.png isn't in the map"))
            }
        } else if grounded == nil, files[HeightGrid.fileName] != nil {
            issues.append(.warning(HeightGrid.fileName, "isn't used: world.terrain.base doesn't describe a grid"))
        }

        // Skins and the cast.
        if skinNames.count > wadLimits.skins { issues.append(.error("skins", "at most \(wadLimits.skins) skins; this map has \(skinNames.count)")) }
        for name in skinNames.sorted() {
            let (skin, skinIssues) = MapSkin.read(files["skins/\(name).json"]!, id: name, textures: textureNames, limits: wadLimits)
            if let skin { report.skins[name] = skin }
            issues += skinIssues
        }
        if let d = files["cast.json"] {
            let (cast, castIssues) = MapCastRider.read(d, skins: skinNames, limits: wadLimits)
            report.cast = cast
            issues += castIssues
        }

        if stopped() { return report }
        if kept {
            report.issues = issues
            return report
        }

        // Models: names and counts, and each read through the bounded OBJ reader (as the app reads it when it's placed),
        // for its triangles: 50,000 at most, a lighter version (far, mid, distant) 5,000. A model counts once with its
        // lighter versions and its bakes for particular routes (`MapWad.family`): a ride draws one of them.
        let families = Set(models.keys.map(MapWad.family))
        if families.count > wadLimits.models {
            issues.append(.error("models", "at most \(wadLimits.models) models (a model's lighter versions and its bakes for routes, <name>--<route>, count with it); this map has \(families.count)"))
        }
        report.modelFamilies = families.count
        for (name, levels) in models.sorted(by: { $0.key < $1.key }) where !levels.contains(.near) {
            for level in levels.sorted(by: { $0.rawValue < $1.rawValue }) {
                issues.append(.error("models/\(name)\(level.rawValue).obj", level == .hi
                    ? "is the most detailed version of models/\(name).obj, which isn't there"
                    : "is a lighter version of models/\(name).obj, which isn't there"))
            }
        }
        report.models = models.filter { $0.value.contains(.near) }.keys.sorted()
        // And how each stands where it's placed (`ModelGround`: where its lowest point is), for the warnings below.
        var shapes: [String: ModelGround.Shape] = [:]
        for (name, levels) in models.sorted(by: { $0.key < $1.key }) {
            for level in MapWad.ModelLevel.allCases where levels.contains(level) {
                if stopped() { return report }
                let path = "models/\(name)\(level.rawValue).obj"
                do {
                    let obj = try OBJModel.read(files[path]!, limits: level == .near || level == .hi ? .model : .far)
                    switch level {
                    case .near:
                        report.triangles[name] = obj.triangles
                        shapes[name] = ModelGround.shape(obj)
                    case .far: report.farTriangles[name] = obj.triangles
                    case .mid, .distant: report.lighterTriangles[name + level.rawValue] = obj.triangles
                    case .hi: report.hiTriangles[name] = obj.triangles
                    }
                } catch let e as OBJError {
                    issues.append(.error(path, e.description))
                } catch {
                    issues.append(.error(path, "\(error)"))
                }
            }
        }
        let placers = ["props.json", "landmarks.json", "city-kit.json", "life.json", "viewpoints.json", "villages.json", "crowds.json"]
        // theme.json's plants place models too (wherever Bikar's own would grow), so each must be in models/.
        let plants = report.theme?.plants ?? [:]
        for (kind, model) in plants.sorted(by: { $0.key < $1.key }) {
            if let model, !report.models.contains(model) {
                issues.append(.error("theme.json plants.\(kind)", "“\(model)” isn't in models/"))
            }
        }
        if !models.isEmpty, !placers.contains(where: { files[$0] != nil }), sceneNames.isEmpty, plants.values.allSatisfy({ $0 == nil }) {
            issues.append(.warning("models", "nothing places these models: props.json puts them on the map"))
        }

        // Textures: PNGs, square, with power-of-two sides.
        if textureNames.count > wadLimits.textures { issues.append(.error("textures", "at most \(wadLimits.textures) textures; this map has \(textureNames.count)")) }
        var decoded = 0
        // The ground's textures (theme.json's, and its zones') may be 2048 px; sky pictures are strips round the horizon.
        let grounds = report.theme?.groundTextures ?? [], skies = report.theme?.skyTextures ?? []
        for name in textureNames.sorted() {
            let path = "textures/\(name)"
            guard let (w, h) = PNGHeader.size(files[path]!) else { issues.append(.error(path, "isn't a PNG")); continue }
            if let p = MapTextureBudget.problem(width: w, height: h, ground: grounds.contains(name), sky: skies.contains(name)) {
                issues.append(.error(path, p))
                continue
            }
            if w != h, skies.contains(name), report.theme?.textures.subtracting(skies).contains(name) == true {
                issues.append(.error(path, "is \(w)×\(h) px: it's a sky picture, so it can't be the ground's or the road's too (those are square)"))
                continue
            }
            report.textures[name] = w
            decoded += w * h * 4
        }
        // Billboards' pictures: JPEGs or PNGs, 16–2048 px each way, decoded within the same budget as the textures.
        if billboardNames.count > wadLimits.textures { issues.append(.error("billboards", "at most \(wadLimits.textures) pictures; this map has \(billboardNames.count)")) }
        for name in billboardNames.sorted() {
            let path = "billboards/\(name)"
            guard let (w, h) = PictureHeader.size(files[path]!) else { issues.append(.error(path, "isn't a JPEG or a PNG")); continue }
            if let p = MapTextureBudget.pictureProblem(width: w, height: h) { issues.append(.error(path, p)); continue }
            decoded += w * h * 4
        }
        if decoded > wadLimits.textureBytes {
            issues.append(.error("textures", "they take \((decoded >> 20).formatted()) MB decoded (with the billboards' pictures); at most \((wadLimits.textureBytes >> 20).formatted()) MB"))
        }
        // A skin's attachments: the map's own models, light enough for a field of riders.
        for (id, s) in report.skins.sorted(by: { $0.key < $1.key }) where !s.attach.isEmpty {
            var full = 0, far = 0, distant = 0
            for (part, model) in s.attach.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                guard report.models.contains(model) else {
                    issues.append(.error("skins/\(id).json attach.\(part.rawValue)", "“\(model)” isn't in models/"))
                    continue
                }
                full += report.triangles[model] ?? 0
                far += report.farTriangles[model] ?? 0
                distant += report.lighterTriangles[model + MapWad.ModelLevel.distant.rawValue] ?? 0
            }
            if full > MapSkin.maxAttachTriangles {
                issues.append(.error("skins/\(id).json attach", "its models are \(full.formatted()) triangles together; at most \(MapSkin.maxAttachTriangles.formatted()) a rider"))
            }
            if far > MapSkin.maxAttachFarTriangles {
                issues.append(.error("skins/\(id).json attach", "their far versions are \(far.formatted()) triangles together; at most \(MapSkin.maxAttachFarTriangles.formatted()) a rider"))
            }
            if distant > MapSkin.maxAttachDistantTriangles {
                issues.append(.error("skins/\(id).json attach", "their distant versions are \(distant.formatted()) triangles together; at most \(MapSkin.maxAttachDistantTriangles.formatted()) a rider"))
            }
        }
        // A skin's own bike and shoes: the map's own models, under armour that stands in for the rider, and light.
        for (id, s) in report.skins.sorted(by: { $0.key < $1.key }) where !s.gear.isEmpty {
            var full = 0, far = 0, distant = 0
            for (piece, model) in s.gear.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                guard report.models.contains(model) else {
                    issues.append(.error("skins/\(id).json gear.\(piece.rawValue)", "“\(model)” isn't in models/"))
                    continue
                }
                let worn = piece == .wheel || piece == .shoe ? 2 : 1
                full += worn * (report.triangles[model] ?? 0)
                far += worn * (report.farTriangles[model] ?? 0)
                distant += worn * (report.lighterTriangles[model + MapWad.ModelLevel.distant.rawValue] ?? 0)
            }
            for (what, count, most) in [("its models are", full, MapSkin.maxGearTriangles), ("their far versions are", far, MapSkin.maxGearFarTriangles),
                                        ("their distant versions are", distant, MapSkin.maxGearDistantTriangles)] where count > most {
                issues.append(.error("skins/\(id).json gear", "\(what) \(count.formatted()) triangles together (two wheels, two shoes); at most \(most.formatted()) a rider"))
            }
            if s.hides != .rider || !MapSkin.covers(Set(s.attach.keys)).contains(.body) {
                issues.append(.warning("skins/\(id).json gear", "is drawn only with “hides”: “rider” and armour on the whole body; Bikar's bike shows"))
            }
        }
        // A skin that hides Bikar's rider: what of it still shows, close to and at each distance, where the armour (or a
        // lighter version of it) doesn't cover it.
        for (id, s) in report.skins.sorted(by: { $0.key < $1.key }) where s.hides == .rider {
            let worn = s.attach.filter { report.models.contains($0.value) }
            func shows(_ has: (String) -> Bool) -> [MapSkin.Piece] {
                let covered = MapSkin.covers(Set(worn.filter { has($0.value) }.keys))
                return MapSkin.Piece.allCases.filter { !covered.contains($0) }
            }
            let levels: [(String, [MapSkin.Piece])] = [
                ("close to", shows { _ in true }),
                ("from 15 m (the far versions)", shows { report.farTriangles[$0] != nil }),
                ("beyond 60 m (the distant versions)", shows { report.lighterTriangles[$0 + MapWad.ModelLevel.distant.rawValue] != nil }),
            ]
            for (when, pieces) in levels where !pieces.isEmpty {
                issues.append(.warning("skins/\(id).json hides", "Bikar's rider still shows \(when) where the armour doesn't cover it: \(pieces.map(\.rawValue).joined(separator: ", "))"))
            }
        }
        if let you = report.theme?.youWear, report.skins[you] == nil {
            issues.append(.error("theme.json youWear", "“\(you)” isn't one of the map's skins (skins/<name>.json)"))
        }
        for (id, s) in report.skins { if let t = s.jerseyTexture, let w = report.textures[t], w != 512 { issues.append(.warning("skins/\(id).json jerseyTexture", "\(t) is \(w) px; jersey textures are 512 px")) } }
        for (id, s) in report.skins { if let t = s.jerseyTint, let w = report.textures[t], w != 512 { issues.append(.warning("skins/\(id).json jerseyTint", "\(t) is \(w) px; jersey textures are 512 px")) } }

        // The card's picture.
        if let d = files["preview.png"] {
            if let (w, h) = PNGHeader.size(d) {
                if w != h || w < 64 || w > 1024 { issues.append(.error("preview.png", "is \(w)×\(h) px: make it square, 512 px")) }
                else {
                    report.preview = w
                    if w != 512 { issues.append(.warning("preview.png", "is \(w) px; 512 px is best")) }
                }
            } else {
                issues.append(.error("preview.png", "isn't a PNG"))
            }
        }

        // Where models go (props.json, and the scenes it places) and how they're drawn.
        if sceneNames.count > wadLimits.scenes { issues.append(.error("scenes", "at most \(wadLimits.scenes) scenes; this map has \(sceneNames.count)")) }
        // What each book says, as read, for where the models stand (`ModelGround.places`).
        var books = ModelGround.Books()
        var placing = MapPlacedTriangles.Books()
        for name in sceneNames.sorted() {
            let (scene, sceneIssues) = PropScene.check(files["scenes/\(name).json"]!, name: name, models: Set(report.models))
            books.scenes[name] = scene
            issues += sceneIssues
        }
        if let d = files["roadside.json"] {
            let (book, bookIssues) = RoadsideBook.check(d, scenes: sceneNames)
            books.roadside = book
            issues += bookIssues
        }
        if let d = files["villages.json"] {
            let (book, bookIssues) = VillageBook.check(d, scenes: sceneNames, models: Set(report.models))
            books.villages = book
            issues += bookIssues
        }
        // What moves (life.json) and what the roads build by rule (structures.json).
        if let d = files["life.json"] {
            let (book, bookIssues) = LifeBook.check(d, models: Set(report.models), routes: Set(file.routes.map(\.id)))
            placing.life = book
            issues += bookIssues
        }
        if let d = files["structures.json"] {
            let (book, bookIssues) = StructureBook.check(d)
            issues += bookIssues
            for (i, a) in (book?.avenues ?? []).enumerated() where !a.model.hasPrefix("base:") && !report.models.contains(a.model) {
                issues.append(.error("structures.json: avenues[\(i)].model", "the map has no model “\(a.model)”"))
            }
        }
        // A city's books (landmarks.json, city-kit.json, signs.json) and the roadside's viewpoints: read strictly, and
        // everything they name is in the map (its models, textures, routes and sign styles) or a library's.
        let routeIDs = Set(file.routes.map(\.id))
        var signStyles: Set<String>?
        if let d = files["signs.json"] {
            let (kit, kitIssues) = SignKit.check(d, textures: report.textures)
            signStyles = kit.map { Set($0.styles.keys) }
            issues += kitIssues
        }
        if let d = files["landmarks.json"] {
            let (book, bookIssues) = LandmarkBook.check(d, models: Set(report.models), textures: textureNames, routes: routeIDs, signStyles: signStyles)
            placing.landmarks = book
            issues += bookIssues
        }
        if let d = files["city-kit.json"] { issues += CityKit.check(d, models: Set(report.models), textures: Set(textureNames)).issues }
        // The drawn map (chart.json and its picture).
        if let d = files[ChartBook.entry] {
            issues += ChartBook.check(d, files: files, network: file.world.network != nil,
                                      landmarkKinds: book == nil ? nil : (book!.map { Set($0.sites.map(\.kind)) } ?? []),
                                      villageKinds: villageBook.flatMap { $0 }.map { Set($0.kinds.keys) }).issues
        } else {
            for p in ChartBook.pictures where files[p] != nil { issues.append(.warning(p, "isn't used: there's no chart.json to name it")) }
        }
        if let d = files["viewpoints.json"] {
            let (boards, boardIssues) = RoadsideBoards.check(d, models: Set(report.models))
            books.viewpoints = boards
            issues += boardIssues
        }
        // The map's own crowd (crowds.json): by country (a biome, or "all"), its models the map's own or Bikar's.
        if let d = files["crowds.json"] {
            do {
                let book = try CrowdBook.read(d)
                books.crowds = book
                for (country, crowd) in book.crowds.sorted(by: { $0.key < $1.key }) {
                    if country != "all", Biome(fileName: country) == nil {
                        issues.append(.error("crowds.json crowds.\(country)", "isn't a country: one of world.regions' biomes (\(Biome.allCases.map { "\($0)" }.joined(separator: ", "))) or \"all\""))
                    }
                    for m in crowd.models where !m.hasPrefix("base:") && !report.models.contains(m) {
                        issues.append(.error("crowds.json crowds.\(country).models", "“\(m)” isn't in models/ (or Bikar's own, base:<name>)"))
                    }
                    if let gather = crowd.gather {
                        for m in gather.parked where !m.hasPrefix("base:") && !report.models.contains(m) {
                            issues.append(.error("crowds.json crowds.\(country).gather.parked", "“\(m)” isn't in models/ (or Bikar's own, base:<name>)"))
                        }
                        for k in gather.at where !setPieces.contains(k) {
                            issues.append(.warning("crowds.json crowds.\(country).gather.at", "no set piece is a “\(k)” (landmarks.json's sites): this country's race crowds stand nowhere but in its groups"))
                        }
                    }
                }
            } catch let e as MapDecodeError {
                issues.append(.error("crowds.json \(e.path)".trimmingCharacters(in: .whitespaces), e.message))
            } catch {
                issues.append(.error("crowds.json", "\(error)"))
            }
        }
        if let d = files["props.json"] {
            let (props, propIssues) = checkProps(d, models: Set(report.models), scenes: sceneNames, routes: Set(file.routes.map(\.id)), billboards: billboardNames, limits: wadLimits)
            books.props = props
            issues += propIssues
            // A wall or a fence bent along the road (`bend`) with copies further apart than a segment is long: a length,
            // a gap, a length. Laid end to end (no `every`) it runs on unbroken.
            for (i, p) in (props?.props ?? []).enumerated() {
                guard case .along(let a) = p.place, a.bend, let every = a.every, case .model(let ref) = p.thing,
                      let shape = shapes[ref] else { continue }
                let length = Double(shape.size.z) * p.scale
                if length > 0.1, every > length + 0.05 {
                    issues.append(.warning("props.json props[\(i)].along.every", String(format: "copies every %g m of a %.2g m segment leave a %.2g m gap after each: leave every out to lay them end to end", every, length, every - length)))
                }
            }
        }
        // The triangles the map's own models come to once they're placed.
        placing.props = books.props
        placing.scenes = books.scenes
        report.placedTriangles = MapPlacedTriangles.most(placing, triangles: report.triangles, lengths: shapes.mapValues { Double($0.size.z) },
                                                         routes: Dictionary(routes.map { ($0.id, $0.lapLength) }, uniquingKeysWith: { a, _ in a }))
        if report.placedTriangles > wadLimits.placedTriangles {
            issues.append(.warning("models", "the map's own models come to \(report.placedTriangles.formatted()) triangles once they're all placed; keep them to "
                                   + "\(wadLimits.placedTriangles.formatted()), or a ride may leave some out: fewer copies, or lighter models"))
        }
        // What the map stands on its own road (`MapOnRoad`).
        if let props = books.props {
            let lines = routes.map { r in
                let box = file.routes.first { $0.id == r.id }?.unitBox(in: file.world) ?? file.world.box
                return r.lap.drawn.pts.map { box.origin + $0 * box.size }
            }
            issues += MapOnRoad.issues(props, scenes: books.scenes, shapes: shapes, roads: MapOnRoad.Roads(lines), stop: stop)
        }
        // Models standing in the ground, or over it, wherever the map stands them on it (`ModelGround`).
        let (groundIssues, offGround) = ModelGround.issues(shapes: shapes, places: ModelGround.places(books))
        issues += groundIssues
        report.offGround = offGround
        if let d = files["materials.json"] {
            do {
                let m = try ModelMaterials.read(d)
                if m.materials.count > wadLimits.materials { issues.append(.error("materials.json", "at most \(wadLimits.materials) materials")) }
                // A ride draws a map's world projections each in a place of its own, sixteen at most.
                let worldLooks = m.worldLooks.count
                if worldLooks > ModelMaterials.worldLooksLimit {
                    issues.append(.warning("materials.json", "\(worldLooks) looks laid by \"project\": \"world\": only the first \(ModelMaterials.worldLooksLimit) (by material name) are drawn, the rest in their colours"))
                }
                for (name, mat) in m.materials.sorted(by: { $0.key < $1.key }) {
                    // Its texture, and a projected texture's normal map: the map's own, or Bikar's (`base:`, in Base/textures).
                    for (field, named) in [("texture", mat.texture), ("normal", mat.project?.normal)] {
                        guard let t = named, !t.hasPrefix(ModelMaterials.basePrefix) else { continue }
                        if !textureNames.contains(t) { issues.append(.error("materials.json \(name).\(field)", "“\(t)” isn't in textures/ (or Bikar's own, base:<name>.png)")) }
                        // A sky picture (wider than it's tall) is drawn only round the horizon.
                        if let w = report.textures[t], let (pw, ph) = files["textures/\(t)"].flatMap(PNGHeader.size), pw != ph {
                            issues.append(.error("materials.json \(name).\(field)", "“\(t)” is \(w)×\(ph) px: only a sky picture may be wider than it's tall"))
                        }
                    }
                    // A projected texture is laid on plain and drape faces, and on a tree's `sway` faces in the world's
                    // metres; leaves, windows, water… keep their own looks.
                    if let project = mat.project {
                        let look = ModelMaterials.look(String(name.split(separator: "/").last ?? Substring(name)))
                        if look == .sway, project.space == .box {
                            issues.append(.warning("materials.json \(name).project", "sway faces carry the wind's weights in their vt: lay their picture with \"project\": \"world\" (box isn't drawn on them)"))
                        } else if look != .plain && look != .drape && look != .sway {
                            issues.append(.warning("materials.json \(name).project", "\(look.rawValue) faces aren't drawn in a projected texture (only plain, drape and sway faces are): they keep their colours"))
                        }
                        if ModelMaterials.isTint(String(name.split(separator: "/").last ?? Substring(name))), mat.project?.own == true {
                            issues.append(.warning("materials.json \(name).own", "a tint takes each copy's colour: the picture's own colours it only where the game sets none"))
                        }
                    }
                }
            } catch {
                issues.append(.error("materials.json", "\(error)"))
            }
        }

        if stopped() { return report }
        report.issues = issues
        return report
    }

    /// Points to ask about by place: whether any is within a distance of a spot, looking only at those in the squares
    /// round it.
    struct NearPoints {
        private var cells: [SIMD2<Int>: [SIMD2<Double>]] = [:]
        private let reach: Double

        init(_ points: [SIMD2<Double>], within reach: Double) {
            self.reach = reach
            for p in points { cells[cell(p), default: []].append(p) }
        }

        private func cell(_ p: SIMD2<Double>) -> SIMD2<Int> {
            SIMD2(Int(clamped: (p.x / reach).rounded(.down)), Int(clamped: (p.y / reach).rounded(.down)))
        }

        func near(_ m: SIMD2<Double>) -> Bool {
            guard !cells.isEmpty else { return false }
            let c = cell(m)
            for i in -1...1 {
                for j in -1...1 {
                    if let list = cells[c &+ SIMD2(i, j)], list.contains(where: { simd_distance_squared($0, m) < reach * reach }) { return true }
                }
            }
            return false
        }
    }

    /// props.json: read once (`MapProps.check`), its counts, and that every model it places is the map's own or
    /// Bikar's (`base:`), every scene one of the map's scenes/ and every route one of its routes.
    static func propsIssues(_ data: Data, models: Set<String>, scenes: Set<String> = [], routes: Set<String>, billboards: Set<String> = [],
                            limits: MapWadLimits) -> [MapIssue] {
        checkProps(data, models: models, scenes: scenes, routes: routes, billboards: billboards, limits: limits).issues
    }

    /// props.json as `propsIssues` checks it, and the props when they read.
    static func checkProps(_ data: Data, models: Set<String>, scenes: Set<String> = [], routes: Set<String>, billboards: Set<String> = [],
                           limits: MapWadLimits) -> (props: MapProps?, issues: [MapIssue]) {
        var l = MapProps.Limits.standard
        l.placements = limits.props
        return MapProps.check(data, models: models, scenes: scenes, routes: routes, billboards: billboards, limits: l)
    }
}

extension MapReport {
    /// A report of a map that couldn't be read at all.
    public init(failure: MapIssue) { self.init(issues: [failure]) }
}

// MARK: - The app's designs

extension MapReport {
    /// A checked `.bikarwad`'s routes as the app rides them: ids namespaced by the map's ID (`ring@3fa2c81b09d4`), no
    /// network number (solo only), the base scenery of the regions they run through, the map's lakes, and its theme.
    /// Empty unless the map checked out.
    public var wadDesigns: [RouteDesign] {
        guard ok, wad != nil, var file, let hash = contentHash else { return [] }
        let passed = Set(routes.map(\.id))
        file.routes = file.routes.filter { passed.contains($0.id) }
        // The same door as Bikar's own maps (`MapFile.rideDesigns`), as a map a rider added.
        return file.rideDesigns(.added(contentHash: hash), theme: theme, skins: skins.keys.sorted().compactMap { skins[$0] }, cast: cast)
    }
}

extension MapFile {
    /// The country a route runs through, from the world's regions: each region weighs `exp(−2.2 (d / radius)²)` at
    /// the route's points (as the biome field blends them); biomes with at least 15% of the weight, heaviest first, up
    /// to three. Empty with no regions (any country).
    public static func regionScenery(_ world: World, _ route: Route) -> [String] {
        var weight: [String: Double] = [:]
        for p in route.points {
            for g in world.regions where Biome(fileName: g.biome) != nil {
                let d = simd_distance(p, g.centre) / max(g.radius, 1)
                weight[g.biome, default: 0] += exp(-2.2 * d * d)
            }
        }
        let total = weight.values.reduce(0, +)
        guard total > 1e-9 else { return [] }
        return Array(weight.filter { $0.value / total >= 0.15 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map(\.key))
    }
}
