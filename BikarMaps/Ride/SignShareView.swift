import SwiftUI
import UIKit
import BikarCore
import BikarNet

/// Signing the map with your own key, the public-race rule, exporting and sharing its file, and sending it to the Map
/// gallery.
struct SignShareView: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @State private var yourKey: Identity?
    /// Why your key couldn't be read, if there may be one.
    @State private var keyProblem: String?
    @State private var signing = false
    @State private var signProblem: String?
    @State private var signedNote: String?
    /// The map packed as it is now, for sharing, opening and emailing, and its ID.
    @State private var packed: (id: String, url: URL, bytes: Int)?
    @State private var packing = false
    @State private var note: String?
    @State private var shareAnchor = AnchorHolder()
    @State private var mailAnchor = AnchorHolder()

    private var isBuiltIn: Bool { if case .builtIn = project.source { true } else { false } }
    private var signature: MapSignature {
        MapSignature.of(project.report, files: project.files, builtIn: isBuiltIn, yourKey: yourKey?.publicKey)
    }
    private var checkedID: String? { project.report?.contentHash?.hex }

    var body: some View {
        Form {
            signatureSection
            PublicRaceSection(project: project)
            shareSection
            gallerySection
        }
        .formStyle(.grouped)
        .readableWidth()
        .task {
            readKey()
            // `-maps-sign-now` (debug builds, with `-maps-test-key`): signs once the check is in, for checks.
            if RideLaunch.signsNow, let key = yourKey {
                while project.report == nil || project.checking { try? await Task.sleep(for: .milliseconds(200)) }
                if signature != .signedByYou { sign(with: key) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AuthorKey.didChange)) { _ in readKey() }
        .task(id: checkedID) { await pack() }
    }

    // MARK: Signing

    private func readKey() {
        if let test = RideLaunch.testKey { yourKey = test; return }
        let state = AuthorKey.state()
        yourKey = state.identity
        keyProblem = state.problem
    }

    private var signatureSection: some View {
        Section {
            LabeledContent {
                if project.checking { ProgressView().controlSize(.small) }
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(signature.title).font(.headline)
                        Text(signature.detail).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: signature.symbol)
                        .foregroundStyle(signature == .checkedByBikar || signature == .bikarsOwn ? .green : signature == .signedByYou ? .blue : .secondary)
                }
            }
            if isBuiltIn {
                Text("Bikar's own maps are signed by Bikar. Edit a copy to make a map of your own from it.").font(.callout).foregroundStyle(.secondary)
                Button("Edit a Copy") { studio.editCopy() }
            } else if project.isReadOnly {
                Text("Signing changes the map's files, so it needs a copy of your own. A rider's map you sign becomes yours to share.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Edit a Copy") { studio.editCopy() }
            } else if let yourKey {
                HStack {
                    Button {
                        sign(with: yourKey)
                    } label: {
                        Label(signature == .signedByYou ? "Sign Again" : "Sign with Your Key", systemImage: "signature")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(signing || project.report?.ok != true || signature == .signedByYou)
                    .help("Put your key in map.json as the author's and sign the map, as `bikar map sign` does")
                    if signing { ProgressView().controlSize(.small) }
                    Spacer()
                    Text("Your key \(yourKey.shortID)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if project.report?.ok == false { Text("Fix the map's errors first: a map that doesn't check out can't be signed.").font(.callout).foregroundStyle(.orange) }
                if signature == .checkedByBikar {
                    Text("Signing it with your key makes you its author: a new version, which Bikar hasn't checked.").font(.callout).foregroundStyle(.orange)
                }
                Text("Signing puts your key in map.json as the author's, so the map gets a new ID; any change after it needs signing again. Bikar's maintainers' signature (Checked by Bikar) is theirs to give: send the map to the gallery.")
                    .font(.callout).foregroundStyle(.secondary)
            } else if let keyProblem {
                Text("Your signing key couldn't be read. \(keyProblem) If the Keychain is locked, or asked whether to let Bikar Maps in, unlock it or allow it and try again.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Try Again") { readKey() }.buttonStyle(.borderedProminent)
                    Button("Settings…") { studio.showingSettings = true }
                }
            } else {
                Text("You haven't a signing key yet. Make one here (it's kept in your Keychain), or import the one `bikar map keygen` made in Settings.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Make My Key") {
                        do { yourKey = try AuthorKey.make() } catch { readKey(); signProblem = "The key couldn't be made: \(error)" }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Settings…") { studio.showingSettings = true }
                }
            }
            if let signedNote { Label(signedNote, systemImage: "checkmark.seal").foregroundStyle(.green) }
            if let signProblem { Text(signProblem).foregroundStyle(.red) }
        } header: {
            Text("Signature")
        }
    }

    private func sign(with id: Identity) {
        signProblem = nil
        signedNote = nil
        signing = true
        let wad = project.wad
        Task {
            defer { signing = false }
            do {
                let signed = try await Task.detached(priority: .userInitiated) { try AuthorKey.signed(wad, by: id) }.value
                let changes = SignChanges.between(project.files, signed.files)
                guard !changes.isEmpty else { return }
                // One step, with signatures.json in it, so it stays.
                project.set(changes, action: "Sign")
                signedNote = "Signed with your key. The map's ID is now \(signed.contentID.prefix(12))…"
            } catch {
                signProblem = "It couldn't be signed: \(error)"
            }
        }
    }

    // MARK: Sharing

    private var shareSection: some View {
        Section {
            LabeledContent("Map ID") {
                Text(checkedID.map { "\($0.prefix(16))…" } ?? "Checking…").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("File") {
                if let packed, packed.id == checkedID {
                    Text("\(packed.url.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: Int64(packed.bytes), countStyle: .file))")
                        .foregroundStyle(.secondary)
                } else if packing {
                    ProgressView().controlSize(.small)
                }
            }
            HStack(spacing: 10) {
                Button { studio.exportOpenMap() } label: { Label("Export .bikarwad…", systemImage: "square.and.arrow.down") }
                    .help("Save the map as one .bikarwad file (⌘E)")
                Button {
                    if let f = currentFile { MapSharing.share([f], from: shareAnchor) }
                } label: { Label("Share…", systemImage: "square.and.arrow.up") }
                    .background(ShareAnchor(holder: shareAnchor))
                    .disabled(currentFile == nil)
                    .help("AirDrop the map to your phone, or send it by Messages or Mail")
                Button("Open in Bikar") { openInBikar() }
                    .disabled(currentFile == nil)
                    .help("Hand the map to Bikar on this Mac: it checks it and asks before adding it")
                Spacer()
            }
            if let note { Text(note).foregroundStyle(.orange).font(.callout) }
        } header: {
            Text("Share the map")
        } footer: {
            Text("Riders open the .bikarwad in Bikar (AirDrop, Messages, Mail, Files) and ride it at once. Everyone in a race must have the same version: every change makes a new map with a new ID.")
        }
    }

    private var currentFile: URL? { packed.flatMap { $0.id == checkedID ? $0.url : nil } }

    private func pack() async {
        guard let id = checkedID, packed?.id != id else { return }
        packing = true
        defer { packing = false }
        do {
            let url = try await MapSharing.packedFile(project.wad, name: project.name)
            let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            packed = (id, url, bytes)
        } catch {
            note = "The map couldn't be packed: \(error.localizedDescription)"
        }
    }

    private func openInBikar() {
        guard let f = currentFile else { return }
        note = nil
        Task {
            if !(await MapSharing.openInBikar(f)) { note = "Bikar didn't open it. Is Bikar installed on this Mac? You can still AirDrop it to your phone." }
        }
    }

    // MARK: The gallery

    private var gallerySection: some View {
        let items = GalleryCheck.items(project.report, bytes: packed?.id == checkedID ? packed?.bytes : nil, signature: signature)
        return Section {
            ForEach(items) { item in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                        Text(item.detail).font(.callout).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: item.state == .met ? "checkmark.circle.fill" : item.state == .missing ? "xmark.circle.fill" : "circle")
                        .foregroundStyle(item.state == .met ? .green : item.state == .missing ? .red : .secondary)
                }
            }
            Text("Sending a map from the app to the gallery's review queue isn't open yet. Until it is, email the file to \(GalleryEmail.address), or open a pull request adding it under community/maps/ in Bikar's repository. A maintainer or a curator rides it, signs it and lists it.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { emailIt() } label: { Label("Email to Bikar…", systemImage: "envelope") }
                    .background(ShareAnchor(holder: mailAnchor))
                    .disabled(currentFile == nil || isBuiltIn || !GalleryCheck.ready(items))
                    .help("A new email to \(GalleryEmail.address) with the map's file attached")
                Button("Copy Address") { UIPasteboard.general.string = GalleryEmail.address }
                Spacer()
            }
        } header: {
            Text("Map gallery")
        } footer: {
            Text("Gallery maps can be downloaded with one tap, rated, and raced on by every rider.")
        }
    }

    private func emailIt() {
        guard let f = currentFile, let id = checkedID else { return }
        let subject = GalleryEmail.subject(name: project.report?.file?.name ?? project.name, version: project.report?.file?.version ?? 1)
        let body = GalleryEmail.body(report: project.report, mapID: id)
        if MapSharing.email(to: GalleryEmail.address, subject: subject, body: body, attaching: f) { return }
        // No Mail account here: the share menu's Mail (or any other way) with the file, and the address on the clipboard.
        UIPasteboard.general.string = GalleryEmail.address
        note = "Mail isn't set up on this Mac, so the share menu is open instead: send the file to \(GalleryEmail.address) (the address is on the clipboard)."
        MapSharing.share([f, body], from: mailAnchor)
    }
}

/// What signing changes, as one step of the project: each file that differs, and signatures.json.
enum SignChanges {
    static func between(_ old: [String: Data], _ new: [String: Data]) -> [String: Data?] {
        var out: [String: Data?] = [:]
        for (path, data) in new where old[path] != data { out[path] = data }
        for path in old.keys where new[path] == nil { out[path] = .some(nil) }
        return out
    }
}
