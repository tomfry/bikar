import SwiftUI
import BikarCore
import BikarApp

// Reporting and hiding maps (App Store rule 1.2; AGENTS.md, "Hidden maps"): the menu on a map's card, the questions it
// asks, the note when the maintainers' hide list takes a map away, and the hidden maps in Settings.

/// A map to report or hide: one of the rider's maps (one they added, or one that comes with Bikar), or a gallery map.
struct MapToHide: Identifiable, Equatable {
    let id: String
    let name: String
    let author: String
}

/// The … on a map's card: Report this map, Hide this map.
struct MapActionsMenu: View {
    let map: MapToHide
    @Binding var reporting: MapToHide?
    @Binding var hiding: MapToHide?
    var identifier = "mapMenu"

    var body: some View {
        Menu {
            Button { reporting = map } label: { Label("Report this map", systemImage: "flag") }
            Button(role: .destructive) { hiding = map } label: { Label("Hide this map", systemImage: "eye.slash") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.cyan)
                .frame(width: 44, height: 44).background(Circle().fill(Theme.faint))
                .contentShape(Circle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("Report or hide \(map.name)")
        .accessibilityIdentifier(identifier)
    }
}

/// The questions the menu asks: why it's being reported (then the email, then whether to hide it too), and whether
/// to hide it.
struct MapHidingDialogs: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Binding var reporting: MapToHide?
    @Binding var hiding: MapToHide?
    /// Reported: the email opened (or couldn't be), and hiding it too is offered.
    @State private var reported: (map: MapToHide, mailed: Bool)?

    func body(content: Content) -> some View {
        content
            // The dialogs close before they run the button tapped (`BikarDialog`), so each button takes its map with it.
            .bikarDialog(reporting.map { tr("Report \($0.name)?", comment: "Reporting a map: the dialog's title. %@ is the map's name.") } ?? "", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }),
                         message: tr("What's wrong with it? Bikar writes an email to \(MapReportMail.address) with the map's name, its author and its ID, for you to send. Nothing is sent without you.",
                                     comment: "Reporting a map: %@ is Bikar's support email address.")) {
                BikarDialogButton(MapReportReason.offensive.title) { [reporting] in report(reporting, .offensive) }
                BikarDialogButton(MapReportReason.copied.title) { [reporting] in report(reporting, .copied) }
                BikarDialogButton(MapReportReason.broken.title) { [reporting] in report(reporting, .broken) }
                BikarDialogButton(tr("Cancel"), role: .cancel) {}
            }
            .bikarDialog(reported.map { tr("Hide \($0.map.name) too?", comment: "After reporting a map: offers to hide it as well. %@ is the map's name.") } ?? "", isPresented: Binding(get: { reported != nil }, set: { if !$0 { reported = nil } }),
                         message: reported.map(reportedMessage)) {
                BikarDialogButton(tr("Hide map"), role: .destructive) { [reported] in if let m = reported?.map { hide(m) } }
                BikarDialogButton(tr("Keep it"), role: .cancel) {}
            }
            .bikarDialog(hiding.map { tr("Hide \($0.name)?", comment: "Hiding a map: the dialog's title. %@ is the map's name.") } ?? "", isPresented: Binding(get: { hiding != nil }, set: { if !$0 { hiding = nil } }),
                         message: tr("It goes from your maps, and Bikar won't offer it again: not from its file, a race's link or anywhere else. Bring it back in Settings, under Hidden maps.")) {
                BikarDialogButton(tr("Hide map"), role: .destructive) { [hiding] in if let m = hiding { hide(m) } }
                BikarDialogButton(tr("Keep it"), role: .cancel) {}
            }
    }

    private func report(_ map: MapToHide?, _ reason: MapReportReason) {
        guard let map else { return }
        guard let url = app.customMaps.report(map.id, name: map.name, author: map.author, reason: reason) else {
            reported = (map, false)
            return
        }
        openURL(url) { opened in reported = (map, opened) }
    }

    private func reportedMessage(_ r: (map: MapToHide, mailed: Bool)) -> String {
        r.mailed
            ? tr("Your email to \(MapReportMail.address) is ready to send. Thank you.\n\nHiding it takes it out of your maps, and Bikar won't offer it again. You can bring it back in Settings.",
                 comment: "After reporting a map: %@ is Bikar's support email address.")
            : tr("Bikar couldn't open an email here. To report it, write to \(MapReportMail.address) with its name, its author (\(r.map.author)) and its ID: \(r.map.id).\n\nHiding it takes it out of your maps, and Bikar won't offer it again. You can bring it back in Settings.",
                 comment: "After reporting a map when no email app opened. Placeholder 1 is Bikar's support email address, 2 the map's author, 3 its ID (a long code).")
    }

    /// Hides it: a ride set up on it moves to Auto, as when a map is deleted.
    private func hide(_ m: MapToHide) {
        let routes = app.customMaps.installed.first { $0.id == m.id }?.routes.map(\.id) ?? []
        if routes.contains(app.setup.request.mapID) { app.setup.request.mapID = "auto" }
        withAnimation(.snappy) { app.customMaps.hide(m.id, name: m.name, author: m.author) }
    }
}

extension View {
    /// The questions `MapActionsMenu` asks, for the maps on this screen.
    func mapHidingDialogs(reporting: Binding<MapToHide?>, hiding: Binding<MapToHide?>) -> some View {
        modifier(MapHidingDialogs(reporting: reporting, hiding: hiding))
    }
}

/// Under Your maps: the maps the maintainers' hide list took off this device, until the rider has read it.
struct MapsWithdrawnNote: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let names = app.customMaps.withdrawn.map(\.name)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "eye.slash.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.orange)
            let list = names.formatted(.list(type: .and).locale(Localizer.shared.locale))
            Text(names.count == 1
                 ? tr("Bikar's maintainers have hidden \(list) from every phone, so it's been taken off this device.", comment: "Your maps: one map was withdrawn. %@ is its name.")
                 : tr("Bikar's maintainers have hidden \(list) from every phone, so they've been taken off this device.", comment: "Your maps: several maps were withdrawn. %@ is their names, as a list."))
                .font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button { withAnimation(.snappy) { app.customMaps.dismissWithdrawn() } } label: {
                Text("OK").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.faint))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dismissWithdrawn")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.orange.opacity(0.4)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mapsWithdrawn")
    }
}

/// A map the rider hid, in Settings, with the way to bring it back.
struct HiddenMapRow: View {
    @Environment(AppModel.self) private var app
    let map: CustomMaps.HiddenMap

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.slash").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(map.name).font(Theme.body(15)).foregroundStyle(.white).lineLimit(1)
                Text("BY \(map.author.uppercased())").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            Button { withAnimation(.snappy) { app.customMaps.unhide(map.id) } } label: {
                Text("UNHIDE").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Theme.faint))
                    .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Unhide \(map.name)")
            .accessibilityIdentifier("unhideMap")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hiddenMap")
    }
}
