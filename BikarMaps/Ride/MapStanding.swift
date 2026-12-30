import Foundation
import BikarCore
import BikarNet

/// Who has signed a map, as riders' phones will see it, and what that means for racing on it.
enum MapSignature: Equatable {
    /// One of Bikar's own maps (in the app, so as trusted as the app).
    case bikarsOwn
    /// Signed by a maintainer's key: **Checked by Bikar**.
    case checkedByBikar
    /// Signed by its author with your key.
    case signedByYou
    /// Signed by its author, with someone else's key.
    case signedBy(author: String, key: String)
    /// It has a signatures file, but no signature in it is over the map as it is now (changed since it was signed).
    case changedSinceSigned
    case unsigned

    static func of(_ report: MapReport?, files: [String: Data], builtIn: Bool, yourKey: Data?) -> MapSignature {
        if builtIn { return .bikarsOwn }
        guard let report else { return files[MapWad.signaturesEntry] == nil ? .unsigned : .changedSinceSigned }
        if report.checkedByBikar { return .checkedByBikar }
        if let key = report.signedBy {
            if let yourKey, key == yourKey { return .signedByYou }
            return .signedBy(author: report.file?.author.name ?? "its author", key: Identity.shortID(key))
        }
        return files[MapWad.signaturesEntry] == nil ? .unsigned : .changedSinceSigned
    }

    var title: String {
        switch self {
        case .bikarsOwn: "One of Bikar's own maps"
        case .checkedByBikar: "Checked by Bikar"
        case .signedByYou: "Signed by you"
        case .signedBy(let author, _): "Signed by \(author)"
        case .changedSinceSigned: "Changed since it was signed"
        case .unsigned: "Unsigned"
        }
    }

    var detail: String {
        switch self {
        case .bikarsOwn: "It comes with Bikar, so every rider has it already."
        case .checkedByBikar: "Bikar's maintainers have ridden it and signed it. Riders add it without a warning."
        case .signedByYou: "Riders see it as yours, signed with your key. Sign it again after every change."
        case .signedBy(_, let key): "Signed with key \(key), which isn't yours. Signing it with your key makes you its author."
        case .changedSinceSigned: "Its signature was over an earlier version. Sign it again so riders see who made it."
        case .unsigned: "Riders can still add it and race on it, after a warning. Sign it so they see it's yours."
        }
    }

    var symbol: String {
        switch self {
        case .bikarsOwn: "checkmark.seal.fill"
        case .checkedByBikar: "checkmark.seal.fill"
        case .signedByYou, .signedBy: "signature"
        case .changedSinceSigned: "exclamationmark.triangle"
        case .unsigned: "seal"
        }
    }

    /// Whether this map can be in Bikar's public races: only Bikar's own and those Bikar has checked.
    var publicRaces: Bool { self == .bikarsOwn || self == .checkedByBikar }

    /// The public-race rule, for this map.
    var publicRaceText: String {
        switch self {
        case .bikarsOwn:
            "This is one of Bikar's own maps, so its routes can be on the public calendar."
        case .checkedByBikar:
            "This map is checked by Bikar, so it can be in public races. Bikar Maps makes private races only."
        default:
            "This map isn't checked by Bikar, so it can't be in public races. It can have private races, which earn no category points. To have it checked, submit it to the Map gallery."
        }
    }
}

/// The Map gallery's requirements (AGENTS.md, "Put it in the Map gallery"), one by one.
struct GalleryCheck: Equatable, Identifiable {
    enum State: Equatable { case met, missing, advice }
    let id: String
    let title: String
    let detail: String
    let state: State

    static func items(_ report: MapReport?, bytes: Int?, signature: MapSignature) -> [GalleryCheck] {
        var out: [GalleryCheck] = []
        let longest = report?.routes.map(\.lapLength).max() ?? 0
        out.append(GalleryCheck(id: "length", title: "A route of 5 km or more",
                                detail: longest > 0 ? "The longest lap is \(Self.km(longest))." : "It has no route yet.",
                                state: longest >= 5000 ? .met : .missing))
        let errors = report?.errors.count ?? 0
        out.append(GalleryCheck(id: "check", title: "Checks out with no errors",
                                detail: report == nil ? "Checking…" : errors == 0 ? "No errors." : "\(errors) error\(errors == 1 ? "" : "s") to fix in Check.",
                                state: report != nil && errors == 0 ? .met : .missing))
        switch signature {
        case .checkedByBikar, .bikarsOwn:
            out.append(GalleryCheck(id: "signed", title: "Signed", detail: "Bikar's maintainers have signed it.", state: .met))
        case .signedBy:
            out.append(GalleryCheck(id: "signed", title: "Signed by its author", detail: "Signed, but not with your key.", state: .advice))
        case .signedByYou:
            out.append(GalleryCheck(id: "signed", title: "Signed by you", detail: "It's listed under your name and key.", state: .met))
        case .unsigned, .changedSinceSigned:
            out.append(GalleryCheck(id: "signed", title: "Signed by you",
                                    detail: "Optional, but it's then listed under your name, with an author page of your maps.", state: .advice))
        }
        if let bytes {
            out.append(GalleryCheck(id: "size", title: "Small enough to send",
                                    detail: "The file is \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)).",
                                    state: bytes <= MapSubmission.maxBytes ? .met : .advice))
        }
        out.append(GalleryCheck(id: "content", title: "Yours, and kind",
                                detail: "Everything in it is yours or credited, and nothing in it is hateful, sexual or abusive. A person checks the pictures.",
                                state: .advice))
        return out
    }

    /// Whether every requirement that must be met is.
    static func ready(_ items: [GalleryCheck]) -> Bool { !items.contains { $0.state == .missing } }

    static func km(_ m: Double) -> String { String(format: "%.1f km", m / 1000) }
}

/// The email that sends a map to Bikar's maintainers for the gallery, while the in-app submission isn't open.
enum GalleryEmail {
    static let address = MapSubmission.email

    static func subject(name: String, version: Int) -> String { "Map for the gallery: \(name) (version \(version))" }

    static func body(report: MapReport?, mapID: String) -> String {
        let f = report?.file
        var lines = ["Hello,", "", "Here's a map I'd like in Bikar's Map gallery. Its file is attached.", ""]
        lines.append("Name: \(f?.name ?? "?")")
        lines.append("Author: \(f?.author.name ?? "?")")
        lines.append("Version: \(f?.version ?? 1)")
        lines.append("Map ID: \(mapID)")
        for r in report?.routes ?? [] {
            lines.append("Route: \(r.name), \(GalleryCheck.km(r.lapLength)) a lap, \(Int(clamped: r.ascent.rounded())) m climbed")
        }
        lines += ["", "Thank you!"]
        return lines.joined(separator: "\n")
    }
}
