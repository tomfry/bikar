import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BikarCore

/// Settings… (⌘,), in a window of its own: your name as an author, your signing key, and where your maps are kept.
struct StudioSettingsView: View {
    static let windowID = "settings"

    @Environment(Studio.self) private var studio
    @State private var name = StudioSettings.savedAuthorName
    @State private var keyState = AuthorKey.state()
    @State private var problem: String?
    @State private var importing = false
    @State private var exportingKey: KeyFileDocument?
    @State private var confirmingDelete = false
    @State private var confirmingReplace = false
    @State private var pendingImport: String?

    private var key: Identity? { keyState.identity }

    var body: some View {
        Form {
            Section {
                LabeledContent("Your name") {
                    TextField("Your name", text: $name, prompt: Text("Ash"))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 220)
                        .onChange(of: name) { _, n in StudioSettings.savedAuthorName = n }
                }
                if let why = StudioSettings.authorNameProblem(name) {
                    Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                }
            } header: {
                Text("Author")
            } footer: {
                Text("New maps are made with this name as their author: 2–16 characters, a rider-style name. Change a map's own in Check › Details.")
            }

            Section {
                if let key {
                    LabeledContent("Your key") {
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill").foregroundStyle(.tint)
                            Text(key.shortID).font(.body.monospaced())
                        }
                    }
                    LabeledContent("Public key") {
                        HStack(alignment: .top, spacing: 6) {
                            Text(key.publicKey.hex)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .lineLimit(2)
                                .frame(maxWidth: 300, alignment: .leading)
                            Button {
                                UIPasteboard.general.string = key.publicKey.hex
                            } label: { Image(systemName: "doc.on.doc").accessibilityLabel("Copy the public key") }
                            .buttonStyle(.borderless)
                            .help("Copy the public key")
                        }
                    }
                    HStack {
                        Button("Export Key File…") { exportingKey = AuthorKey.exportText().map { KeyFileDocument(text: $0) } }
                            .help("Save the key as a file for `bikar map sign --key`, or to keep a copy somewhere safe")
                        Button("Import Key File…") { importing = true }
                            .help("Use a key made by `bikar map keygen` instead of this one")
                        Spacer()
                        Button("Delete Key…", role: .destructive) { confirmingDelete = true }
                    }
                } else if let why = keyState.problem {
                    Text("Your key couldn't be read. \(why) If the Keychain is locked, or asked whether to let Bikar Maps in, unlock it or allow it and try again.")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Try Again") { keyState = AuthorKey.state() }
                            .buttonStyle(.borderedProminent)
                        Button("Import Key File…") { importing = true }
                            .help("Use a key made by `bikar map keygen` in place of the one that can't be read")
                    }
                } else {
                    Text("You haven't got a signing key yet. Make one to sign your maps, so riders see them as yours.")
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Make My Key") { make() }
                            .buttonStyle(.borderedProminent)
                        Button("Import Key File…") { importing = true }
                            .help("Use a key made by `bikar map keygen`")
                    }
                }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                }
            } header: {
                Text("Signing Key")
            } footer: {
                Text(keptWhere + " Signing puts its public half in map.json, and riders see the map as signed by you. Only maps checked by Bikar (signed by its maintainer) can be in public races; any map can be in a private race.")
            }

            Section {
                LabeledContent("Your maps") {
                    HStack {
                        Text(Library.displayPath(Library.folder.path))
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Button("Show in Finder") { Finder.reveal(Library.folder) }
                    }
                }
            } header: {
                Text("Library")
            } footer: {
                Text("Each map is a folder of ordinary files. Changes save a moment after you make them.")
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 460)
        .navigationTitle("Settings")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .plainText], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                problem = "That file couldn't be read."
                return
            }
            if key != nil || keyState.problem != nil { pendingImport = text; confirmingReplace = true } else { importKey(text) }
        }
        .fileExporter(isPresented: Binding(get: { exportingKey != nil }, set: { if !$0 { exportingKey = nil } }),
                      document: exportingKey, contentType: .data, defaultFilename: "map-author.key") { _ in exportingKey = nil }
        .alert("Delete Your Key?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) { AuthorKey.delete(); keyState = AuthorKey.state() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Maps you've signed stay signed, but you can't sign new versions of them as the same author unless you import this key again. Export it first if you might need it.")
        }
        .alert("Replace Your Key?", isPresented: $confirmingReplace) {
            Button("Replace", role: .destructive) { if let t = pendingImport { importKey(t) }; pendingImport = nil }
            Button("Cancel", role: .cancel) { pendingImport = nil }
        } message: {
            Text("The key you have now will be forgotten. Export it first if you've signed maps with it.")
        }
        .onReceive(NotificationCenter.default.publisher(for: AuthorKey.didChange)) { _ in keyState = AuthorKey.state() }
    }

    /// Where the key is kept, in a sentence.
    private var keptWhere: String {
        _ = keyState.problem
        switch AuthorKey.whereKept {
        case .keychain, .nowhere: return "Kept in your Keychain, never in a map."
        case .privateFile: return "Kept in this app's own private folder, readable only by you (this build of the app can't use the Keychain), and never in a map."
        }
    }

    private func make() {
        do {
            keyState = .key(try AuthorKey.make())
            problem = nil
        } catch {
            keyState = AuthorKey.state()
            problem = "\(error)"
        }
    }

    private func importKey(_ text: String) {
        do {
            keyState = .key(try AuthorKey.importKey(text))
            problem = nil
        } catch {
            problem = "\(error)"
        }
    }
}

/// A key file for the save panel: 64 hex characters, as `bikar map keygen` writes.
struct KeyFileDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}
