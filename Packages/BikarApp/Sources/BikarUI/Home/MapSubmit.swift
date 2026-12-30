import MessageUI
import SwiftUI
import UniformTypeIdentifiers
import BikarCore
import BikarApp

/// Submit to gallery (docs/map-gallery.md, "Submitting a map"): a map under Your maps, sent with a short note to the
/// gallery's review queue on bikar.app (`MapSubmission`, `GallerySubmit`). It says first what the gallery asks of a map
/// and what's sent (the file and the note, nothing about the rider), checks the map against the gallery's rules, and
/// offers the other ways in: an email with the file attached, or a pull request to Bikar's repository.
struct MapSubmitSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let map: CustomMaps.Installed

    enum Step: Equatable {
        case checking
        case ready
        case sending
        case sent(MapSubmission.Receipt)
        case failed(MapSubmission.Failure)
    }

    @State private var step: Step = .checking
    @State private var note = ""
    @State private var problems: [String] = []
    @State private var file: URL?
    @State private var data: Data?
    @State private var version = 1
    @State private var mailing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                rules
                switch step {
                case .checking:
                    ProgressView().tint(Theme.cyan).frame(maxWidth: .infinity).padding(.vertical, 20)
                case .ready, .sending:
                    if problems.isEmpty { form } else { problemList }
                case .sent(let receipt):
                    sent(receipt)
                case .failed(let f):
                    failed(f)
                }
                otherWays
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: tr("Submit to gallery", comment: "The page that sends a map to the gallery: its title. Under 24 characters."),
                       subtitle: map.name, done: tr("Close", comment: "Closes a page. Under 10 characters.")) { dismiss() }
        }
        .sheet(isPresented: $mailing) {
            if let file { MailComposer(file: file, subject: mailSubject, body: mailBody).ignoresSafeArea() }
        }
        .task { await prepare() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            MapPreviewImage(url: map.preview, data: nil, fallback: map.routes.first.flatMap { MapLibrary.find($0.id) })
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: map.name.uppercased()).font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                Text("BY \(map.author.uppercased())", comment: "Map gallery card: the map's author. %@ is their name.").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim)
                MapCheckBadge(map: map)
            }
        }
    }

    private var rules: some View {
        GalleryNote(text: tr("The gallery lists maps with at least one route of 5 km or more, that are yours (or credited under a licence that allows it), with nothing copied from other games, films or brands, and nothing hateful or rude. A maintainer or a curator looks at every map and rides it before it's listed, which can take a few days. Sign your map (bikar map sign) to be shown as its author.",
                             comment: "Submit to gallery: what the gallery asks of a map."), symbol: "list.bullet.clipboard")
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("A note for the reviewers (optional)", comment: "Submit to gallery: the label over the note field.")
                .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan)
            TextField("What it is, what you'd like them to know, and how to reach you if you'd like an answer", text: $note, axis: .vertical)
                .lineLimit(3...6)
                .font(Theme.body(14, .medium)).foregroundStyle(.white)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.cyan.opacity(0.35)))
                .onChange(of: note) { if note.count > MapSubmission.maxNote { note = String(note.prefix(MapSubmission.maxNote)) } }
                .accessibilityIdentifier("submitNote")
            Text("Bikar sends the map's file (\(size)) and your note to bikar.app, where they're kept privately for review. The map's author name goes with them, but none of your rides or settings do.",
                 comment: "Submit to gallery: what's sent. %@ is the map file's size.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            GalleryButton(title: step == .sending ? tr("Sending…", comment: "Submit to gallery: while it sends. Under 20 characters.")
                                                  : tr("Send to the gallery", comment: "Submit to gallery: the send button. Under 22 characters."),
                          symbol: "paperplane.fill", primary: true) { send() }
                .disabled(step == .sending)
                .accessibilityIdentifier("submitSend")
        }
    }

    private var problemList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Not yet", comment: "Submit to gallery: the heading over why a map can't be sent yet.").font(Theme.mono(12, .heavy)).foregroundStyle(Theme.orange)
            ForEach(problems, id: \.self) { p in
                Label { Text(p).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(Theme.body(12, .medium)).foregroundStyle(.white)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.orange.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.orange.opacity(0.4)))
        .accessibilityIdentifier("submitProblems")
    }

    private func sent(_ r: MapSubmission.Receipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(r.already ? tr("Already waiting for review", comment: "Submit to gallery: the same map was sent before. Under 30 characters.")
                            : tr("Sent for review", comment: "Submit to gallery: it worked. Under 30 characters."),
                  systemImage: "checkmark.seal.fill")
                .font(Theme.mono(13, .heavy)).foregroundStyle(Theme.lime)
            Text("Thank you. A maintainer or a curator will look at it and ride it. If it's listed, it shows up in the Map gallery for everyone. Your ticket is \(r.ticket): quote it if you write to \(MapSubmission.email).",
                 comment: "Submit to gallery: after sending. %1$@ is the ticket, %2$@ the support address.")
                .font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.lime.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.lime.opacity(0.4)))
        .accessibilityIdentifier("submitSent")
    }

    private func failed(_ f: MapSubmission.Failure) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text(f.message).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "xmark.octagon.fill") }
                .font(Theme.body(12, .medium)).foregroundStyle(.white)
            GalleryButton(title: tr("Try again", comment: "A button: try sending again. Under 16 characters."), symbol: "arrow.clockwise", primary: false) { step = .ready }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.magenta.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.magenta.opacity(0.4)))
        .accessibilityIdentifier("submitFailed")
    }

    /// The other ways in, for a map too big to send from the app, or when bikar.app can't be reached.
    private var otherWays: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Other ways", comment: "Submit to gallery: the heading over email and pull request. Under 16 characters."))
            Text("Email the map's file to \(MapSubmission.email), with a line about it. Or open a pull request adding its folder and .bikarwad under community/maps in Bikar's repository: every map there is checked automatically.",
                 comment: "Submit to gallery: the other ways to send a map. %@ is the support address.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if let file {
                if MFMailComposeViewController.canSendMail() {
                    GalleryButton(title: tr("Email it", comment: "Submit to gallery: write an email with the map attached. Under 16 characters."), symbol: "envelope.fill", primary: false) { mailing = true }
                        .accessibilityIdentifier("submitEmail")
                } else {
                    ShareLink(item: file, subject: Text(mailSubject), message: Text(mailBody)) {
                        Label("SHARE THE FILE", systemImage: "square.and.arrow.up")
                            .font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(Theme.cyan)
                            .background(Capsule().fill(Theme.faint))
                            .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
                    }
                    .accessibilityIdentifier("submitShare")
                }
            }
        }
    }

    private var size: String { Format.bytes(data?.count ?? 0) }
    private var mailSubject: String { "Map for the gallery: \(map.name)" }
    private var mailBody: String {
        "Map: \(map.name) by \(map.author)\nID: \(map.id)\n\n\(MapSubmission.cleanNote(note))"
    }

    /// The map's file (its files as they are, so the same ID), checked against the gallery's rules.
    private func prepare() async {
        guard step == .checking else { return }
        let id = map.id
        let dir = app.customMaps.folder.appendingPathComponent(id, isDirectory: true)
        file = await app.customMaps.shareableFile(id)
        let found = await Task.detached(priority: .userInitiated) { () -> (Data?, [String], Int) in
            guard let wad = try? MapWad.read(folder: dir), wad.contentID == id else {
                return (nil, [tr("Its files have changed since it was added. Add it again.", comment: "Submit to gallery: the map's files don't match its ID.")], 1)
            }
            let zipped = wad.zipped()
            let report = MapValidation.check(wad: wad)
            return (zipped, MapSubmission.problems(report: report, bytes: zipped.count), report.file?.version ?? 1)
        }.value
        (data, problems, version) = found
        if app.gallery.gallery?.maps.contains(where: { $0.id == id }) == true {
            problems.append(tr("It's already in the gallery.", comment: "Submit to gallery: the map is listed already."))
        }
        step = .ready
    }

    private func send() {
        guard let data else { return }
        step = .sending
        let (id, name, author, version, note, url) = (map.id, map.name, map.author, version, note, app.gallery.submitURL)
        Task {
            switch await GallerySubmit.send(file: data, id: id, name: name, author: author, version: version, note: note, to: url) {
            case .success(let r): step = .sent(r)
            case .failure(let f): step = .failed(f)
            }
        }
    }
}

/// The system's email page, with the map attached and the support address filled in.
struct MailComposer: UIViewControllerRepresentable {
    let file: URL
    let subject: String
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([MapSubmission.email])
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        if let data = try? Data(contentsOf: file) {
            vc.addAttachmentData(data, mimeType: "application/octet-stream", fileName: file.lastPathComponent)
        }
        return vc
    }

    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    /// MessageUI calls its delegate on the main thread.
    @MainActor final class Coordinator: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            dismiss()
        }
    }
}
