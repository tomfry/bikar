import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BikarCore
import BikarApp

// MARK: - On the home screen

/// The chosen course's name and lap, at the top of the home screen's course card: a tap opens the map screen.
struct MapRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let d = app.design
        let custom = app.customMaps.map(for: d.id)
        let lap = MapLap.of(d)
        let units = app.settings.units
        Button { app.mapsOpen = true } label: {
            HStack(alignment: .center, spacing: Space.part) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((app.setup.request.mapID == "auto" ? tr("Auto · \(d.name)", comment: "Home screen: the map Bikar picked for you (Auto), then its name.") : d.name).uppercased())
                        .font(Theme.display(20)).foregroundStyle(Theme.sunset).lineLimit(1).minimumScaleFactor(0.6)
                    let size = tr("\(Format.distance(lap.length, units)) \(Format.distanceUnit(units)) lap · \(Format.elevation(lap.course.ascent, units)) up",
                                  comment: "Home screen: the chosen map's lap. Placeholders: its length, the unit (km or mi), its climbing (120 m).")
                    // One line, or its country under its size: never a dot starting a line.
                    ViewThatFits(in: .horizontal) {
                        Text(([size] + [d.sceneryTitle].compactMap { $0 }).joined(separator: " · ")).lineLimit(1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(size).lineLimit(1).minimumScaleFactor(0.7)
                            if let country = d.sceneryTitle { Text(country).lineLimit(1).minimumScaleFactor(0.7) }
                        }
                    }
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
                    if let custom { MapCheckBadge(map: custom) }
                    if let counts = app.courseCount(d).sentence {
                        Text(counts).font(Theme.body(11, .semibold)).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityIdentifier("mapRowCount")
                    }
                }
                Spacer(minLength: 4)
                Label("CHANGE", systemImage: "map.fill").font(Theme.mono(12, .heavy)).lineLimit(1).fixedSize()
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(Theme.faint))
                    .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Map: \(d.name). Change map")
        .accessibilityIdentifier("mapRow")
        // Everyone's totals for it come from the ledger's tallies, fetched while riding with others.
        .task(id: d.id) { app.tallies.want([d]) }
    }
}

/// Whether an added map has been checked by Bikar's maintainers (the maps that come with Bikar are: they're signed
/// with the maintainer's key), or not.
struct MapCheckBadge: View {
    let map: CustomMaps.Installed

    var body: some View {
        let (text, symbol, color): (String, String, Color) = map.checkedByBikar
            ? (tr("CHECKED BY BIKAR", comment: "A map's badge: Bikar's maintainers have checked it. Short, in capitals."), "checkmark.seal.fill", Theme.lime)
            : (tr("NOT CHECKED BY BIKAR", comment: "A map's badge: nobody at Bikar has checked it. Short, in capitals."), "exclamationmark.shield.fill", Theme.orange)
        Label(text, systemImage: symbol).font(Theme.mono(10, .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityIdentifier(map.checkedByBikar ? "mapChecked" : "mapNotChecked")
    }
}

// MARK: - The map screen

/// Choose your map: a page of its own. Bikar's maps (grouped by world), the Map gallery, your maps (the ones you've
/// added, and the ones that come with Bikar: Inferno Run and Box Hill), and the way to add or make your own: a map
/// file, or Bikar Maps on a Mac.
struct MapScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var importing = false
    @State private var deleting: CustomMaps.Installed?
    /// A map whose menu said Report this map, or Hide this map (`MapHidingDialogs`).
    @State private var reporting: MapToHide?
    @State private var hidingMap: MapToHide?
    /// The Map gallery (MapGallery.swift), on top of this screen.
    @State private var galleryOpen = false
    /// A map of yours being sent to the gallery (MapSubmit.swift).
    @State private var submitting: CustomMaps.Installed?

    var body: some View {
        let maps = app.customMaps
        ScrollViewReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    MapPicker().id(Section.bikar)
                    galleryRow
                    yourMaps.id(Section.yours)
                    addOrMake.id(Section.add)
                }
                .padding(Space.page)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .top, spacing: 0) { sections(page) }
        }
        .background(Theme.bg)
        .navigationTitle("Choose your map")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: tr("Choose your map", comment: "The map screen's title."), subtitle: app.design.name) { dismiss() }
        }
        .overlay {
            if maps.checking {
                VStack(spacing: 14) {
                    ProgressView("Checking the map…").tint(Theme.cyan).font(Theme.mono(11, .bold)).foregroundStyle(.white)
                    // A big or a badly made map can take a while.
                    Button { maps.stopChecking() } label: {
                        Text(tr("Cancel").inCapitals).font(Theme.mono(12, .heavy)).foregroundStyle(Theme.cyan)
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6), lineWidth: 1.5))
                    }
                    .buttonStyle(PressScale())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(tr("Cancel"))
                    .accessibilityIdentifier("stopChecking")
                }
                .padding(20).background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.bikarMap, .zip]) { result in
            if case .success(let url) = result { maps.offer(fileAt: url) }
        }
        // The dialog closes before it runs the button tapped (`BikarDialog`), so closing it mustn't clear what Add map
        // adds: its buttons (and a tap outside, which is Cancel) do.
        .bikarDialog(maps.pending.map { tr("Add \($0.name)?", comment: "Adding a map file: the dialog's title. %@ is the map's name.") } ?? "", isPresented: Binding(get: { maps.pending != nil }, set: { _ in }),
                     message: maps.pending.map(pendingMessage)) {
            BikarDialogButton(tr("Add map", comment: "Adding a map file: the button that adds it. Short."), role: .primary) {
                if let id = maps.confirm() { withAnimation(.snappy) { app.setup.request.mapID = id } }
            }
            BikarDialogButton(tr("Cancel"), role: .cancel) { maps.pending = nil }
        }
        .bikarDialog(maps.failureIsSetAside ? tr("Hidden maps") : tr("Couldn't add this map"), isPresented: Binding(get: { maps.failure != nil }, set: { if !$0 { maps.failure = nil } }),
                     message: maps.failure) {
            BikarDialogButton(tr("OK"), role: .cancel) { maps.failure = nil }
        }
        .bikarDialog(deleting.map { tr("Delete \($0.name)?", comment: "Asks before deleting for good a map you added, or a ride. %@ is the map's name, or the ride's course.") } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                     message: deleting?.bundled == true
                        ? tr("Its files are deleted from this device, and Bikar won't add it again: you can get it back from the Map gallery. Your rides on it stay in your history.",
                             comment: "Deleting one of the maps that come with Bikar (Inferno Run, Box Hill): the dialog's message.")
                        : tr("Its files are deleted from this device. Your rides on it stay in your history.")) {
            BikarDialogButton(tr("Delete map"), role: .destructive) { [deleting] in
                guard let m = deleting else { return }
                if m.routes.contains(where: { $0.id == app.setup.request.mapID }) { app.setup.request.mapID = "auto" }
                withAnimation(.snappy) { maps.remove(m.id) }
            }
            BikarDialogButton(tr("Keep it"), role: .cancel) {}
        }
        .mapHidingDialogs(reporting: $reporting, hiding: $hidingMap)
        .task { app.gallery.loadSaved() }
        .navigationDestination(isPresented: $galleryOpen) { MapGalleryScreen() }
        .sheet(item: $submitting) { m in
            NavigationStack { MapSubmitSheet(map: m) }
                .environment(app)
                .macScaled()
                .sheetSizing(page: false)
                .presentationBackground(Theme.bg)
        }
    }

    // MARK: Getting about

    /// The page's sections, each a tap away under its title: your own maps are a long way down past Bikar's.
    private enum Section: String { case bikar, yours, add }

    private func sections(_ page: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.tight) {
                jump(tr("Bikar's maps", comment: "The map screen: the heading over the maps that come with Bikar."), "map.fill", .bikar, page)
                jump(tr("Your maps", comment: "The map screen: the heading over the maps you've added."), "folder.fill", .yours, page)
                sectionButton(tr("Map gallery", comment: "The map gallery's title. Under 20 characters."), "square.grid.2x2.fill", "mapSection_gallery") { galleryOpen = true }
                jump(tr("Add or make your own", comment: "The map screen: the heading over adding a map file and making maps of your own."), "plus", .add, page)
            }
            .padding(.horizontal, Space.page)
        }
        .padding(.vertical, 6)
        .background(Theme.bg.opacity(0.94))
    }

    private func jump(_ title: String, _ symbol: String, _ to: Section, _ page: ScrollViewProxy) -> some View {
        sectionButton(title, symbol, "mapSection_\(to.rawValue)") { withAnimation(.snappy) { page.scrollTo(to, anchor: .top) } }
    }

    private func sectionButton(_ title: String, _ symbol: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(Theme.body(13, .bold)).lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(Theme.faint))
                .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.35)))
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(id)
    }

    // MARK: The gallery

    /// The way into the Map gallery: maps riders made, from bikar.app.
    private var galleryRow: some View {
        Button { galleryOpen = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.yellow)
                    .frame(width: 44, height: 44).background(Circle().fill(Theme.yellow.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("MAP GALLERY", comment: "The map screen: the way into the gallery of maps riders made. Short, in capitals.")
                        .font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text("Maps riders made, looked at by Bikar's maintainers: browse, rate and race them.",
                         comment: "The map screen: under MAP GALLERY.")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.system(size: 14, weight: .heavy)).foregroundStyle(Theme.cyan)
            }
            .neonCard(Theme.yellow.opacity(0.6), padding: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("openGallery")
    }

    /// Under one of your maps: send it to the gallery, or that it's there already. Not for the maps that come with Bikar
    /// (they're Bikar's, and in the gallery already).
    @ViewBuilder private func submitRow(_ m: CustomMaps.Installed) -> some View {
        if !m.bundled {
            if app.gallery.gallery?.maps.contains(where: { $0.id == m.id }) == true {
                Label("IN THE MAP GALLERY", systemImage: "square.grid.2x2.fill").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.yellow)
            } else {
                Button { submitting = m } label: {
                    Label("SUBMIT TO GALLERY", systemImage: "paperplane.fill")
                        .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Theme.faint))
                        .overlay(Capsule().strokeBorder(Theme.yellow.opacity(0.5)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("submitMap")
            }
        }
    }

    private func pendingMessage(_ p: CustomMaps.Pending) -> String {
        let units = app.settings.units
        let routes = p.routes.map {
            tr("\($0.name): \(Format.distance($0.length, units)) \(Format.distanceUnit(units)), \(Format.elevation($0.ascent, units)) up",
               comment: "Adding a map file: one of its routes. Placeholders: the route's name, its length, the unit (km or mi), its climbing (120 m).")
        }
        let byline = p.signedByAuthor ? tr("By \(p.author) (signed).", comment: "Adding a map file: who made it, and they signed it. %@ is the author's name.")
            : tr("By \(p.author).", comment: "Adding a map file: who made it. %@ is the author's name.")
        return (p.checkedByBikar ? tr("Checked by Bikar.", comment: "Adding a map file: Bikar's maintainers have checked it.") : CustomMaps.warning)
            + "\n\n" + byline + " " + routes.joined(separator: " · ")
    }

    // MARK: Your maps

    @ViewBuilder private var yourMaps: some View {
        let maps = app.customMaps.installed
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Your maps", comment: "The map screen: the heading over the maps you've added."),
                          trailing: maps.isEmpty ? nil : tr("\(maps.count) MAPS", comment: "The map screen: how many maps you've added. Short, in capitals."))
            if !app.customMaps.withdrawn.isEmpty { MapsWithdrawnNote() }
            if maps.isEmpty {
                Text("Maps you add are kept here: open a .bikarwad file from Files, AirDrop, Mail or Safari, or add one below.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            }
            ForEach(maps) { m in yourMap(m) }
        }
        .task(id: maps.map(\.id)) { app.tallies.want(maps.flatMap { $0.routes.compactMap { MapLibrary.find($0.id) } }) }
    }

    private func yourMap(_ m: CustomMaps.Installed) -> some View {
        let chosen = app.setup.request.mapID
        let units = app.settings.units
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                MapPreviewImage(url: m.preview, data: nil, fallback: m.routes.first.flatMap { MapLibrary.find($0.id) })
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.name.uppercased()).font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text("BY \(m.author.uppercased())").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim)
                    MapCheckBadge(map: m)
                    // Its stars, from the gallery's summary and the ratings this device holds (MapRatings).
                    if let r = app.mapRatings.summary(for: m.id) { RatingStars(mean: r.mean, count: r.count, size: 10) }
                }
                Spacer(minLength: 0)
                MapActionsMenu(map: MapToHide(id: m.id, name: m.name, author: m.author), reporting: $reporting, hiding: $hidingMap)
                Button { deleting = m } label: {
                    Image(systemName: "trash").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.magenta)
                        .frame(width: 44, height: 44).background(Circle().fill(Theme.faint))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(m.name)")
                .accessibilityIdentifier("deleteMap")
            }
            if !m.blurb.isEmpty {
                Text(m.blurb).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(m.routes) { r in
                        if let d = MapLibrary.find(r.id) {
                            MapTile(design: d, selected: chosen == d.id, dimmed: false, resolvedName: nil,
                                    detail: tr("\(Format.distance(r.length, units)) \(Format.distanceUnit(units).inCapitals) · \(Format.elevation(r.ascent, units).inCapitals) UP",
                                            comment: "A map tile: a route's length, its unit (KM or MI) and its climbing (120 M). Short, in capitals."),
                                    count: app.courseCount(d)) {
                                withAnimation(.snappy) { app.setup.request.mapID = d.id }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            if let d = m.routes.first(where: { $0.id == chosen }).flatMap({ MapLibrary.find($0.id) }) { CourseCountLine(count: app.courseCount(d)) }
            submitRow(m)
        }
        .neonCard(m.routes.contains { $0.id == chosen } ? Theme.yellow : Theme.violet.opacity(0.5), padding: 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("yourMap")
    }

    // MARK: Add or make your own

    /// Bikar Maps' page on bikar.app: the Mac app for making maps (on an iPhone or iPad, the page says it's for a Mac).
    static let bikarMapsPage = URL(string: "https://www.bikar.app/bikar-maps")!

    /// A map file to add, and the way to make one: Bikar Maps on a Mac, or by hand from AGENTS.md.
    @ViewBuilder private var addOrMake: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Add or make your own", comment: "The map screen: the heading over adding a map file and making maps of your own."))
            OutlineButton(title: tr("ADD A MAP FILE"), symbol: "doc.badge.plus") { importing = true }
                .accessibilityIdentifier("addMapFile")
            Text("A map is one .bikarwad file. Bikar checks every file in it before it's added, and maps can't run code.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            VStack(alignment: .leading, spacing: 10) {
                Label("MAKE YOUR OWN", systemImage: "hammer.fill").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow)
                bikarMapsLink
                Text("Or write one by hand: a map is a folder of plain files (map.json for its roads and climbs, theme.json for its sky, skins and a cast of bots). AGENTS.md in Bikar's open-source code is the guide, and any person or AI agent can follow it.",
                     comment: "The map screen: under the link to Bikar Maps. AGENTS.md is a file's name: keep it as it is.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.yellow.opacity(0.3)))
        }
    }

    /// Make maps on your Mac with Bikar Maps: its page on bikar.app, in the browser.
    private var bikarMapsLink: some View {
        Button { openURL(Self.bikarMapsPage) } label: {
            HStack(spacing: 12) {
                Image(systemName: "laptopcomputer").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.yellow)
                    .frame(width: 40, height: 40).background(Circle().fill(Theme.yellow.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Make maps on your Mac with Bikar Maps",
                         comment: "The map screen: the link to Bikar Maps' page on bikar.app (Bikar Maps is the Mac app for making maps: keep its name as it is).")
                        .font(Theme.body(13, .bold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Text("From a ride you've recorded, with its real roads and heights, or from a blank map.",
                         comment: "The map screen: under the link to Bikar Maps, what it makes maps from.")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.cyan)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.yellow.opacity(0.45)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier("bikarMapsLink")
    }
}

/// A map's picture: its preview.png, or the shape of its first route.
struct MapPreviewImage: View {
    let url: URL?
    let data: Data?
    let fallback: RouteDesign?
    /// Read and decoded once, away from the main thread.
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().interpolation(.none).scaledToFill()
            } else if let fallback {
                MapThumbnail(design: fallback, color: Theme.yellow)
            } else {
                Image(systemName: "map").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.dim)
            }
        }
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.violet.opacity(0.4)))
        .task(id: url) { image = await Self.read(data, url) }
    }

    nonisolated static func read(_ data: Data?, _ url: URL?) async -> UIImage? {
        guard let image = data.flatMap(UIImage.init(data:)) ?? url.flatMap({ UIImage(contentsOfFile: $0.path) }) else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }
}
