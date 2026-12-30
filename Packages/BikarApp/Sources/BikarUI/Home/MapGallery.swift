import SwiftUI
import UIKit
import BikarCore
import BikarApp

// The Map gallery (docs/map-gallery.md): maps from bikar.app's signed index, to browse by tag, sort by rating, newest or
// most ridden, and search; a card for each (its picture, profile, length, climb, author, stars and whether Bikar checked
// it); a page for each map with one tap to download it (the checked download path, with its warning for a map Bikar
// hasn't checked) and then to race friends on it; and a page for each author. Report and hide are the map screen's own.

/// The maps hidden from this rider: their own, and the maintainers' list.
@MainActor private func hiddenMaps(_ app: AppModel) -> Set<String> {
    Set(app.customMaps.hidden.map(\.id)).union(app.customMaps.maintainersHidden)
}

/// Map gallery: opened from the map screen.
struct MapGalleryScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tag: MapGallery.Tag?
    @State private var sort: MapGallery.Sort = .rating
    @State private var search = ""

    var body: some View {
        let g = app.gallery
        let maps = g.browse(tag: tag, search: search, sort: sort, hidden: hiddenMaps(app)) { app.mapRatings.summary(for: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                searchField
                tags
                sorts
                if let problem = g.problem {
                    GalleryNote(text: problem, symbol: "wifi.exclamationmark")
                    OutlineButton(title: tr("TRY AGAIN"), symbol: "arrow.clockwise") { Task { await g.refresh() } }
                        .disabled(g.loading).opacity(g.loading ? 0.4 : 1)
                        .accessibilityIdentifier("galleryTryAgain")
                }
                if g.gallery == nil {
                    if g.loading {
                        ProgressView().tint(Theme.cyan).frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if g.url == nil {
                        GalleryNote(text: tr("The map gallery isn't read in this launch.", comment: "Map gallery: shown in test launches that don't read the gallery."), symbol: "nosign")
                    }
                } else if maps.isEmpty {
                    Text(search.isEmpty && tag == nil ? "No maps in the gallery yet." : "No maps match.",
                         comment: "Map gallery: when the list is empty (no maps at all, or none for the search or tag).")
                        .font(Theme.body(15, .medium)).foregroundStyle(Theme.dim).padding(.vertical, 12)
                    if !search.isEmpty || tag != nil {
                        OutlineButton(title: tr("All maps", comment: "Map gallery: the tag chip that shows every map. Under 14 characters."), symbol: "arrow.counterclockwise") {
                            withAnimation(.snappy) { search = ""; tag = nil }
                        }
                        .accessibilityIdentifier("galleryShowAll")
                    }
                }
                LazyVStack(spacing: 12) {
                    ForEach(maps) { e in
                        GalleryCard(entry: e)
                    }
                }
                GalleryNote(text: tr("Every map in the gallery has been looked at by Bikar's maintainers or a curator they trust. Made one? Submit it from its card under Your maps.",
                                     comment: "Map gallery: the note at the foot of the list."), symbol: "checkmark.shield")
            }
            .padding(16)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await g.refresh() }
        .background(Theme.bg)
        .navigationTitle("Map gallery")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: tr("Map gallery", comment: "The map gallery's title. Under 20 characters."),
                       subtitle: g.gallery.map { tr("\($0.maps.count) maps from bikar.app", comment: "Map gallery: under the title. %lld is how many maps it lists.") },
                       back: true) { dismiss() }
        }
        .galleryDownloadDialogs()
        .onAppear { g.open() }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.dim)
            TextField("Search maps, authors, climbs", text: $search)
                .font(Theme.body(15, .medium)).foregroundStyle(.white)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("gallerySearch")
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.dim) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Capsule().fill(Theme.faint))
        .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.35)))
    }

    private var tags: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: tr("All maps", comment: "Map gallery: the tag chip that shows every map. Under 14 characters."), selected: tag == nil) { withAnimation(.snappy) { tag = nil } }
                    .accessibilityIdentifier("galleryTag_all")
                ForEach(MapGallery.Tag.allCases) { t in
                    Chip(title: t.title, selected: tag == t) { withAnimation(.snappy) { tag = tag == t ? nil : t } }
                        .accessibilityIdentifier("galleryTag_\(t.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var sorts: some View {
        HStack(spacing: 8) {
            Text("SORT", comment: "Map gallery: before the sort choices. Very short.").font(Theme.mono(10, .heavy)).labelTracking(2).foregroundStyle(Theme.dim)
                .fixedSize()
            ForEach(MapGallery.Sort.allCases) { s in
                Chip(title: s.title, selected: sort == s, color: Theme.yellow, fill: true) { withAnimation(.snappy) { sort = s } }
                    .accessibilityIdentifier("gallerySort_\(s.rawValue)")
            }
        }
    }
}

// MARK: - A card

/// One map in the list: its picture (or its profile), name, author, Bikar's check, stars, length and climb, tags. A tap
/// opens its page.
struct GalleryCard: View {
    @Environment(AppModel.self) private var app
    let entry: MapGallery.Entry

    var body: some View {
        let units = app.settings.units
        let main = entry.main
        NavigationLink { GalleryMapPage(id: entry.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                GalleryPicture(entry: entry).frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name.uppercased()).font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text("BY \(entry.author.name.uppercased())", comment: "Map gallery card: the map's author. %@ is their name.")
                        .font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                    GalleryBadge(entry: entry)
                    GalleryRating(id: entry.id)
                    if let main {
                        Text("\(Format.distance(main.length, units)) \(Format.distanceUnit(units)) · \(Format.elevation(main.climb, units)) up",
                             comment: "Map gallery card: the main route's lap and climbing, such as 8.1 km · 168 m up.")
                            .font(Theme.body(12, .semibold)).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
                        ElevationProfile(heights: main.profile).frame(height: 28)
                    }
                    if !entry.tags.isEmpty {
                        Text(verbatim: entry.tags.map(\.title).joined(separator: " · ").inCapitals)
                            .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 0)
                GalleryHaveIt(id: entry.id, previous: entry.previous?.id)
            }
            .neonCard(Theme.violet.opacity(0.5), padding: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("galleryCard")
    }
}

/// A map's picture: the card's preview from the gallery once it's fetched, or the main route's profile meanwhile.
struct GalleryPicture: View {
    @Environment(AppModel.self) private var app
    let entry: MapGallery.Entry
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().interpolation(.none).scaledToFill()
            } else if let main = entry.main {
                ElevationProfile(heights: main.profile).padding(.top, 30)
            } else {
                Image(systemName: "map").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.dim)
            }
        }
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.violet.opacity(0.4)))
        .task(id: entry.id) { await app.gallery.loadPreview(for: entry) }
        // Decoded once, away from the main thread, when the picture's here.
        .task(id: app.gallery.preview(for: entry)) { image = await MapPreviewImage.read(app.gallery.preview(for: entry), nil) }
        .accessibilityHidden(true)
    }
}

/// Checked by Bikar, or reviewed by a curator.
struct GalleryBadge: View {
    @Environment(AppModel.self) private var app
    let entry: MapGallery.Entry

    var body: some View {
        if entry.status == .checked {
            Label("CHECKED BY BIKAR", systemImage: "checkmark.seal.fill")
                .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("galleryChecked")
        } else {
            let who = entry.reviewer.flatMap { app.gallery.gallery?.curator($0)?.name } ?? tr("a curator", comment: "Map gallery: who reviewed a map, when their name isn't known.")
            Label("REVIEWED BY \(who.uppercased())", systemImage: "person.badge.shield.checkmark.fill")
                .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("galleryCommunity")
        }
    }
}

/// Its stars, or that nobody has rated it yet.
struct GalleryRating: View {
    @Environment(AppModel.self) private var app
    let id: String
    var size: CGFloat = 11

    var body: some View {
        if let r = app.mapRatings.summary(for: id), r.count > 0 {
            RatingStars(mean: r.mean, count: r.count, size: size)
        } else {
            Text("NOT RATED YET", comment: "Map gallery: a map nobody has rated. Very short.").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
        }
    }
}

/// On a card: a tick if the rider has this map, an arrow if they have the version before.
struct GalleryHaveIt: View {
    @Environment(AppModel.self) private var app
    let id: String
    let previous: String?

    var body: some View {
        let installed = app.customMaps.installed
        if installed.contains(where: { $0.id == id }) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.lime)
                .accessibilityLabel("You have this map")
        } else if let previous, installed.contains(where: { $0.id == previous }) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.yellow)
                .accessibilityLabel("A new version of a map you have")
        }
    }
}

struct GalleryNote: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.yellow)
            Text(text).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.yellow.opacity(0.25)))
    }
}

// MARK: - A map's page

/// One map: its picture, who made it and who checked it, its stars (and the previous version's), every route with its
/// profile, climbs and sprints, and Get it; once it's added, Ride it and Race friends on it.
struct GalleryMapPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var reporting: MapToHide?
    @State private var hidingMap: MapToHide?

    var body: some View {
        let entry = app.gallery.gallery?.maps.first { $0.id == id }
        ScrollView {
            if let entry {
                content(entry).padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
        }
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: entry?.name ?? "", subtitle: entry.map { tr("Version \($0.version)", comment: "A gallery map's page: under its name. %lld is the map's version.") },
                       back: true) { dismiss() }
        }
        .galleryDownloadDialogs()
        .mapHidingDialogs(reporting: $reporting, hiding: $hidingMap)
        // Hidden from here (its menu): there's nothing left to show.
        .onChange(of: app.customMaps.hidden.count) { if hiddenMaps(app).contains(id) { dismiss() } }
    }

    @ViewBuilder private func content(_ e: MapGallery.Entry) -> some View {
        let units = app.settings.units
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                GalleryPicture(entry: e).frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 6) {
                    NavigationLink { GalleryAuthorPage(author: e.author) } label: {
                        HStack(spacing: 4) {
                            Text("BY \(e.author.name.uppercased())", comment: "Map gallery card: the map's author. %@ is their name.")
                            if e.author.key != nil { Image(systemName: "signature") }
                            Image(systemName: "chevron.forward")
                        }
                        .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.cyan)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("galleryAuthor")
                    GalleryBadge(entry: e)
                    GalleryRating(id: e.id, size: 14)
                    if let p = e.previous, let mean = p.mean, (p.count ?? 0) > 0 {
                        Text("The previous version was rated \(Format.number(mean, decimals: 1)).",
                             comment: "A gallery map's page: a new version starts with no ratings. %@ is the old version's stars out of 5, such as 4.3.")
                            .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                    }
                    Text(verbatim: e.tags.map(\.title).joined(separator: " · ").inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(Theme.cyan)
                    Text("\(Format.bytes(e.bytes)) · \(e.license ?? "")",
                         comment: "A gallery map's page: the file's size and the map's licence, such as 0.9 MB · CC-BY-4.0.")
                        .font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
                MapActionsMenu(map: MapToHide(id: e.id, name: e.name, author: e.author.name), reporting: $reporting, hiding: $hidingMap, identifier: "galleryMapMenu")
            }
            if !e.blurb.isEmpty {
                Text(verbatim: e.blurb).font(Theme.body(13, .medium)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            actions(e)
            SectionHeader(title: tr("Routes", comment: "A gallery map's page: the heading over its routes. Under 16 characters."),
                          trailing: Format.integer(e.routes.count))
            ForEach(e.routes) { r in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: r.name.uppercased()).font(Theme.mono(13, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer()
                        Text("\(Format.distance(r.length, units)) \(Format.distanceUnit(units)) · \(Format.elevation(r.climb, units)) up",
                             comment: "Map gallery card: the main route's lap and climbing, such as 8.1 km · 168 m up.")
                            .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.lime)
                    }
                    ElevationProfile(heights: r.profile).frame(height: 48)
                    ForEach(Array(r.segments.enumerated()), id: \.offset) { _, s in
                        Label {
                            Text("\(s.name) · \(Format.distance(s.start, units))–\(Format.distance(s.end, units)) \(Format.distanceUnit(units))",
                                 comment: "A gallery map's page: a climb or sprint and where it is on the lap, such as Molten Stair · 1.2–2.1 km.")
                        } icon: {
                            Image(systemName: s.kind == .kom ? "mountain.2.fill" : "bolt.fill")
                        }
                        .font(Theme.body(11, .semibold)).foregroundStyle(s.kind == .kom ? Theme.magenta : Theme.cyan)
                    }
                }
                .neonCard(Theme.violet.opacity(0.4), padding: 12)
            }
        }
    }

    /// Get it (or its new version); once it's here, Ride it and Race friends on it.
    @ViewBuilder private func actions(_ e: MapGallery.Entry) -> some View {
        let installed = app.customMaps.installed.first { $0.id == e.id }
        let downloading = app.gallery.downloading.contains(e.id)
        // The route its card shows (the map's own, usually), as the design the library has it (`<route>@<12 hex>`).
        let shown = e.main.map { "\($0.id)@" }
        if let installed, let route = installed.routes.first(where: { shown.map($0.id.hasPrefix) ?? false }) ?? installed.routes.first {
            HStack(spacing: 10) {
                GalleryButton(title: tr("Ride it", comment: "A gallery map's page: ride the map you've added. Under 16 characters."), symbol: "play.fill", primary: true) {
                    withAnimation(.snappy) { app.setup.request.mapID = route.id }
                    app.mapsOpen = false
                }
                .accessibilityIdentifier("galleryRide")
                GalleryButton(title: tr("Race friends on it", comment: "A gallery map's page: make a private race on the map. Under 22 characters."), symbol: "person.3.fill", primary: false) {
                    app.raceFriends(on: route.id)
                }
                .accessibilityIdentifier("galleryRace")
            }
        } else {
            let update = e.previous.map { p in app.customMaps.installed.contains { $0.id == p.id } } ?? false
            GalleryButton(title: downloading ? tr("Downloading…", comment: "A gallery map's page: while the map downloads. Under 20 characters.")
                                 : update ? tr("Get version \(e.version)", comment: "A gallery map's page: download the new version of a map you have. %lld is the version. Under 20 characters.")
                                 : tr("Get it", comment: "A gallery map's page: download and add the map. Under 16 characters."),
                          symbol: "arrow.down.circle.fill", primary: true) {
                app.gallery.download(e)
            }
            .disabled(downloading)
            .accessibilityIdentifier("galleryGet")
            Text("Bikar downloads it (\(Format.bytes(e.bytes))), checks every file and that it's this map, and asks before it's added.",
                 comment: "A gallery map's page: under Get it. %@ is the file's size.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct GalleryButton: View {
    let title: String
    let symbol: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title.uppercased(with: Localizer.shared.locale), systemImage: symbol)
                .font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(primary ? .black : Theme.cyan)
                .background(Capsule().fill(primary ? AnyShapeStyle(Theme.sunset) : AnyShapeStyle(Theme.faint)))
                .overlay(Capsule().strokeBorder(primary ? .clear : Theme.cyan.opacity(0.6)))
        }
        .buttonStyle(PressScale())
    }
}

// MARK: - An author's page

/// Every map in the gallery by one author: by their key (a map they signed), or by name for maps without one.
struct GalleryAuthorPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let author: MapGallery.Entry.Author
    var body: some View {
        let maps = app.gallery.gallery?.maps(by: author, hidden: hiddenMaps(app)) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let key = author.key, let k = Data(hex: key) {
                    Label("Signs maps with the key \(Identity.shortID(k))", systemImage: "signature")
                        .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan)
                } else {
                    Label("Doesn't sign maps: these are grouped by name", systemImage: "questionmark.circle")
                        .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
                }
                ForEach(maps) { e in GalleryCard(entry: e) }
            }
            .padding(16).frame(maxWidth: 900).frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: author.name, subtitle: tr("\(maps.count) maps in the gallery", comment: "An author's page: under their name. %lld is how many of their maps the gallery lists."),
                       back: true) { dismiss() }
        }
    }
}

// MARK: - Adding a downloaded map

/// The yes before a downloaded map is added: Bikar's check or the warning, who reviewed it, who made it, its size,
/// where it came from and its routes. Then it's added like any map (`CustomMaps.install`), remembering the address.
struct GalleryDownloadDialogs: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        let g = app.gallery
        content
            .bikarDialog(g.fetched.map { tr("Add \($0.entry.name)?", comment: "Map gallery: the question before a downloaded map is added. %@ is its name.") } ?? "",
                         isPresented: Binding(get: { g.fetched != nil }, set: { _ in }), message: g.fetched.map(message)) {
                BikarDialogButton(tr("Add map", comment: "A button: add the map to your maps."), role: .primary) { add() }
                BikarDialogButton(tr("Cancel"), role: .cancel) { g.fetched = nil }
            }
            .bikarDialog(tr("Couldn't get this map", comment: "Map gallery: the title when a download fails."),
                         isPresented: Binding(get: { g.failure != nil }, set: { if !$0 { g.failure = nil } }), message: g.failure) {
                BikarDialogButton(tr("OK"), role: .cancel) { g.failure = nil }
            }
    }

    private func message(_ f: GalleryService.Fetched) -> String {
        let units = app.settings.units
        let report = f.download.report
        let routes = report.routes.map {
            tr("\($0.name): \(Format.distance($0.lapLength, units)) \(Format.distanceUnit(units)), \(Format.elevation($0.ascent, units)) up",
               comment: "Adding a map file: one of its routes. Placeholders: the route's name, its length, the unit (km or mi), its climbing (120 m).")
        }
        let size = Format.bytes(f.download.bytes)
        let author = report.file?.author.name ?? f.entry.author.name
        var check = report.checkedByBikar ? tr("Checked by Bikar.", comment: "Before adding a map: a map the maintainers signed.") : CustomMaps.warning
        if !report.checkedByBikar, let key = f.entry.reviewer, report.endorsedBy.contains(where: { $0.hex == key }),
           let name = app.gallery.gallery?.curator(key)?.name {
            check = tr("Reviewed for Bikar's gallery by \(name).", comment: "Before adding a community map: who reviewed it. %@ is the curator's name.") + " " + check
        }
        return check + "\n\n" + tr("By \(author). \(size) from \(f.download.host).", comment: "Before adding a map: who made it, its size and where it came from.")
            + " " + routes.joined(separator: " · ")
    }

    private func add() {
        guard let f = app.gallery.fetched else { return }
        app.gallery.fetched = nil
        do {
            try app.customMaps.install(f.download.report, from: f.download.url)
        } catch {
            app.gallery.failure = tr("Couldn't add the map: \(String(describing: error))", comment: "Map gallery: adding a downloaded map failed. %@ is why.")
        }
    }
}

extension View {
    /// The questions a gallery download asks, on the screen it was started from.
    func galleryDownloadDialogs() -> some View { modifier(GalleryDownloadDialogs()) }
}
