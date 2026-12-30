import SwiftUI
import BikarCore

/// The map at a glance: its card, its ID, who signed it, its size and what's in it, and each route with its lap,
/// climbing and profile.
struct CheckOverview: View {
    let model: CheckModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                HStack(alignment: .top, spacing: 14) {
                    idCard
                    signatureCard
                }
                contentsCard
                routesSection
            }
            .padding(16)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var project: MapProject { model.project }

    // MARK: The card

    private var header: some View {
        let file = model.report?.file
        return HStack(alignment: .top, spacing: 16) {
            if let d = project.data("preview.png") {
                PictureThumb(data: d, key: "preview-\(d.count)-\(d.hashValue)", maxPixel: 256)
                    .frame(width: 128, height: 128)
            } else {
                RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1))
                    .frame(width: 128, height: 128)
                    .overlay(Image(systemName: "map").font(.largeTitle).foregroundStyle(.secondary))
                    .help("No preview.png: the map's card in Bikar shows a drawing of its route instead")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(file?.name ?? project.name).font(.largeTitle.bold())
                Text(byline(file)).foregroundStyle(.secondary)
                if let blurb = file?.blurb, !blurb.isEmpty {
                    Text(blurb).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    Label(sourceText, systemImage: sourceSymbol).font(.callout).foregroundStyle(.secondary)
                    Button("Edit Details…") { model.tab = .details }
                        .buttonStyle(.borderless)
                        .disabled(project.isReadOnly)
                }
            }
            Spacer()
        }
    }

    private func byline(_ f: MapFile?) -> String {
        guard let f else { return "map.json can't be read" }
        var bits = ["by \(f.author.name)", "version \(f.version)"]
        if let l = f.license { bits.append(l) }
        if let c = f.created { bits.append("made \(c)") }
        bits.append("id \(f.id)")
        return bits.joined(separator: " · ")
    }

    private var sourceText: String {
        switch project.source {
        case .folder(let u): "Your map, in \(u.lastPathComponent)/"
        case .builtIn(let p): "Bikar's own map (\(p)): read-only"
        case .file(let u): "A map file you opened (\(u.lastPathComponent)): read-only"
        }
    }

    private var sourceSymbol: String {
        switch project.source {
        case .folder: "folder"
        case .builtIn: "globe.europe.africa"
        case .file: "doc"
        }
    }

    // MARK: ID and signatures

    private var idCard: some View {
        let id = project.checkedID ?? "Working it out…"
        return CheckCard("Map ID", symbol: "number", trailing: AnyView(CopyButton(text: id).disabled(project.checkedID == nil))) {
            Text(id)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text("What races, ratings and hiding know it by. Every phone in a race needs this exact map: change any file and it's a new map with a new ID. A race code carries its first 12 bytes, \(String(id.prefix(24)).uppercased()).")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var signatureCard: some View {
        let s = model.signatures
        return CheckCard("Signatures", symbol: "signature") {
            if let s {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol(s.status))
                        .font(.title)
                        .foregroundStyle(colour(s.status))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.title3.bold())
                        Text(s.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(s.signers) { signer in
                    HStack {
                        Text(signer.short).font(.system(.callout, design: .monospaced).bold())
                        Text(signer.role).font(.callout)
                        Spacer()
                        CopyButton(text: signer.key, label: "Copy Key").labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                    .help(signer.key)
                }
                if s.status == .unsigned || s.status == .signedByAuthor {
                    Button("Sign in Ride & Race…") { model.go(.ride) }
                        .disabled(project.isReadOnly)
                        .help(project.isReadOnly ? "Edit a copy of this map to sign it" : "Sign it with your own key")
                }
            } else {
                ProgressView()
            }
        }
    }

    private func symbol(_ s: SignatureSummary.Status) -> String {
        switch s {
        case .checkedByBikar: "checkmark.seal.fill"
        case .signedByAuthor: "signature"
        case .unsigned: "seal"
        case .builtIn: "globe.europe.africa"
        }
    }

    private func colour(_ s: SignatureSummary.Status) -> Color {
        switch s {
        case .checkedByBikar: .green
        case .signedByAuthor: .blue
        case .unsigned: .orange
        case .builtIn: .blue
        }
    }

    // MARK: What's in it

    private var contentsCard: some View {
        CheckCard("What's in it", symbol: "shippingbox") {
            let files = project.files
            let raw = files.values.reduce(0) { $0 + $1.count }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                GridRow {
                    fact("Size", model.analysis.map { "\(bytesText($0.packed)) packed" } ?? "…", "\(bytesText(raw)) unzipped")
                    fact("Files", "\(files.count)", "of 512")
                    fact("Routes", "\(model.report?.file?.routes.count ?? 0)", model.report?.routes.isEmpty == false ? lapRange : "")
                }
                GridRow {
                    fact("Models", "\(model.report?.modelFamilies ?? 0)", "\((model.report?.triangles.values.reduce(0, +) ?? 0).formatted()) triangles")
                    fact("Pictures", "\(model.analysis?.pictures.count ?? 0)", textureMB)
                    fact("Text", "\(model.analysis?.texts.count ?? 0) pieces", "names, blurbs and lines")
                }
            }
            if let line = themeLine { Text(line).font(.callout).foregroundStyle(.secondary) }
            if let line = worldLine { Text(line).font(.callout).foregroundStyle(.secondary) }
        }
    }

    private func fact(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(minWidth: 150, alignment: .leading)
    }

    private var lapRange: String {
        let laps = model.report?.routes.map(\.lapLength) ?? []
        guard let lo = laps.min(), let hi = laps.max() else { return "" }
        return lo == hi ? String(format: "%.1f km lap", lo / 1000) : String(format: "%.1f to %.1f km laps", lo / 1000, hi / 1000)
    }

    private var textureMB: String {
        guard let pics = model.analysis?.pictures else { return "" }
        let decoded = pics.filter { $0.kind == .texture || $0.kind == .billboard }.reduce(0) { $0 + $1.width * $1.height * 4 }
        return String(format: "%.1f MB of textures decoded", Double(decoded) / 1_048_576)
    }

    private var themeLine: String? {
        guard let r = model.report else { return nil }
        var parts: [String] = []
        if let t = r.theme {
            var bits: [String] = []
            if let time = t.time { bits.append(time.rawValue) }
            if let w = t.weather { bits.append(w.rawValue) }
            if let m = t.music { bits.append("\(m.rawValue) music") }
            if t.pixelArt { bits.append("pixel art") }
            if (t.water.glow ?? 0) > 0 { bits.append("glowing water") }
            if t.sky.texture != nil { bits.append("a sky picture") }
            if !t.zones.isEmpty { bits.append("\(t.zones.count) zone\(t.zones.count == 1 ? "" : "s")") }
            parts.append("Theme: " + (bits.isEmpty ? "its own colours" : bits.joined(separator: ", ")))
        }
        if !r.skins.isEmpty { parts.append("\(r.skins.count) skin\(r.skins.count == 1 ? "" : "s")") }
        if !r.cast.isEmpty { parts.append("a cast of \(r.cast.count): " + r.cast.map { "\($0.name) \($0.emoji)" }.joined(separator: ", ")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var worldLine: String? {
        guard let w = model.report?.file?.world else { return nil }
        var parts = [String(format: "World: a %.1f km box", w.box.size / 1000)]
        if let g = w.geo { parts.append(String(format: "on the Earth at %.4f, %.4f", g.origin.x, g.origin.y)) }
        if !w.regions.isEmpty { parts.append("\(w.regions.count) region\(w.regions.count == 1 ? "" : "s") (" + Set(w.regions.map(\.biome)).sorted().joined(separator: ", ") + ")") }
        if let t = w.terrain {
            var bits: [String] = []
            func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }
            if !t.hills.isEmpty { bits.append(count(t.hills.count, "hill")) }
            if !t.lakes.isEmpty { bits.append(count(t.lakes.count, "lake")) }
            if !t.coasts.isEmpty { bits.append(count(t.coasts.count, "coast")) }
            if t.grid != nil { bits.append("a height grid") }
            if !bits.isEmpty { parts.append(bits.joined(separator: ", ")) }
        }
        if !w.villages.isEmpty { parts.append("\(w.villages.count) village\(w.villages.count == 1 ? "" : "s")") }
        if let n = w.network { parts.append("\(n.roads.count) road\(n.roads.count == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    // MARK: Routes

    @ViewBuilder private var routesSection: some View {
        let routes = model.report?.routes ?? []
        let named = model.report?.file?.routes ?? []
        Text("Routes").font(.title3.bold()).padding(.top, 4)
        if routes.isEmpty {
            if named.isEmpty {
                Text("No routes yet.").foregroundStyle(.secondary)
            } else {
                Label("No route can be ridden until its errors are fixed.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                Button("Show Issues") { model.tab = .issues }
            }
        }
        ForEach(routes, id: \.id) { r in routeCard(r) }
        let failed = named.filter { n in !routes.contains { $0.id == n.id } }
        ForEach(failed, id: \.id) { r in
            CheckCard(r.name, symbol: "xmark.octagon") {
                Text("This route doesn't pass the check, so riders can't ride it. Its errors are under Issues.")
                    .foregroundStyle(.secondary)
                Button("Show in Plan") { model.go(.plan(StudioFocus(route: r.id), placement: nil)) }
            }
        }
    }

    private func routeCard(_ r: MapRouteSummary) -> some View {
        CheckCard(r.name, symbol: "point.topleft.down.to.point.bottomright.curvepath") {
            HStack(alignment: .top, spacing: 16) {
                RouteSketch(lap: r.lap)
                    .frame(width: 130, height: 130)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .tertiarySystemBackground)))
                VStack(alignment: .leading, spacing: 8) {
                    routeStats(r)
                    ProfileChart(lap: r.lap).frame(height: 110)
                    if !r.banners.isEmpty {
                        Text(r.banners.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                    routeButtons(r)
                }
            }
        }
    }

    private func routeStats(_ r: MapRouteSummary) -> some View {
        let gallery = r.lapLength >= MapGallery.listedLap - 0.5
        let perKm = r.ascent / max(r.lapLength / 1000, 0.1)
        return HStack(spacing: 18) {
            stat(String(format: "%.2f km", r.lapLength / 1000), "lap")
            stat("\(Int(clamped: r.ascent.rounded())) m", "climbing")
            stat(String(format: "%.0f m/km", perKm), "steepness")
            if r.forks > 0 { stat("\(r.forks)", r.forks == 1 ? "fork" : "forks") }
            Spacer()
            Label(gallery ? "5 km or more" : "Under 5 km", systemImage: gallery ? "checkmark.circle" : "info.circle")
                .font(.caption)
                .foregroundStyle(gallery ? Color.green : Color.secondary)
                .help(gallery ? "Long enough for the gallery" : "The gallery needs at least one route of 5 km or more; a short crit is fine as an extra route")
        }
    }

    private func routeButtons(_ r: MapRouteSummary) -> some View {
        HStack {
            Text("id \(r.id) · physics \(String(r.physicsHash.prefix(12)))")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .help("Phones race each other only when their laps' physics match")
            Spacer()
            Button("Show in Plan") { model.go(.plan(StudioFocus(route: r.id), placement: nil)) }
            Button("Ride in Street View") { model.go(.street(StudioFocus(route: r.id, lap: 0))) }
            Button("Test Ride") {
                model.studio?.routeID = r.id
                model.studio?.mode = .ride
            }
        }
        .controlSize(.small)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}
