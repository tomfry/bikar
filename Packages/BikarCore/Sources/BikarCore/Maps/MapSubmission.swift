import Foundation

/// Sending a map to the gallery's review queue (docs/map-gallery.md, "Submitting a map"): "Submit to gallery" on a map
/// under Your maps sends its `.bikarwad` and a short note to a small function on bikar.app, which checks its size,
/// limits how often, and keeps it privately for review. Nothing is listed until a maintainer or a curator has reviewed
/// it (`bikar gallery review`, `add`).
///
/// The request carries the map and the note, and nothing about the rider: no identity, no settings, no rides. The
/// fallbacks, for a map too big to send this way or when the function can't be reached, are an email to Bikar's
/// support address with the file attached, or a pull request to `community/maps` in bikar-content, Bikar's content repository.
public enum MapSubmission {
    /// The function's address (status.json can move it: `helpers.gallery`, under `https://www.bikar.app/hs/serverless/`).
    public static let defaultHelper = URL(string: "https://www.bikar.app/hs/serverless/bikar-gallery-submit")!
    /// The most the app sends: HubSpot's functions take a request of about 6 MB, and the file goes as base64 (a third
    /// bigger). Bigger maps go by email or pull request.
    public static let maxBytes = 4_000_000
    /// The note, in characters.
    public static let maxNote = 500
    /// Where a map goes by email instead.
    public static let email = "support@bikar.app"

    public struct Failure: Error, Equatable, CustomStringConvertible, Sendable {
        public let message: String
        /// The function can't take it, but an email or a pull request can (too big, or the function can't be reached).
        public let tryEmail: Bool
        public init(_ m: String, tryEmail: Bool = false) {
            message = m
            self.tryEmail = tryEmail
        }
        public var description: String { message }
    }

    /// What stops a map from being submitted: it doesn't check out, it has no route of 5 km or more (the gallery's
    /// rule), or it's too big to send from the app.
    public static func problems(report: MapReport, bytes: Int) -> [String] {
        var out: [String] = []
        if !report.ok {
            out.append(tr("It doesn't check out: fix what `bikar map check` lists first.", comment: "Submit to gallery: why a map can't be sent."))
        }
        if let why = MapGallery.listingProblem(lapLengths: report.routes.map(\.lapLength)) { out.append(why) }
        if bytes > maxBytes {
            out.append(tr("At \(Format.bytes(bytes)) it's too big to send from the app (the most is 4 MB). Email it instead, or open a pull request.",
                          comment: "Submit to gallery: why a map can't be sent from the app. %@ is the map file's size, such as 6.2 MB."))
        }
        return out
    }

    /// The note as it's sent: no control characters, single spaces at the ends trimmed, at most `maxNote` characters.
    public static func cleanNote(_ s: String) -> String {
        let kept = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0 == "\n" || $0.value >= 0x20 && $0.value != 0x7F }))
        return String(kept.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNote))
    }

    /// The request's body: JSON with the map's ID (which the function checks against the file), its name, author and
    /// version, the note, the app's version, and the file as base64.
    public static func body(file: Data, id: String, name: String, author: String, version: Int, note: String, app: String) -> Data {
        let o: JSONValue = .object([
            "id": .string(id), "name": .string(name), "author": .string(author), "version": .number(Double(version)),
            "note": .string(cleanNote(note)), "app": .string(app), "bytes": .number(Double(file.count)),
            "file": .string(file.base64EncodedString()),
        ])
        return o.canonicalData
    }

    /// The function's answer to a submission.
    public struct Receipt: Equatable, Sendable {
        /// What the queue calls it: quote it in an email about the map.
        public var ticket: String
        /// The same map (the same ID) was already waiting for review.
        public var already: Bool
    }

    /// Reads the function's reply: 200 with `{"status": "queued" | "already", "ticket": …}`, or an error
    /// `{"from": "helper", "message": …}`.
    public static func read(status: Int, body: Data) -> Result<Receipt, Failure> {
        let v = try? JSONValue.parse(body, limits: JSONValue.ParseLimits(depth: 4, values: 64, stringBytes: 1024))
        var o: [String: JSONValue] = [:]
        if case .object(let d)? = v { o = d }
        func str(_ k: String) -> String? { if case .string(let s)? = o[k] { String(s.prefix(300)) } else { nil } }
        if status == 200, let s = str("status"), s == "queued" || s == "already", let ticket = str("ticket") {
            return .success(Receipt(ticket: ticket, already: s == "already"))
        }
        let said = str("message")
        switch status {
        case 413:
            return .failure(Failure(said ?? tr("The map is too big to send this way.", comment: "Submit to gallery: the function refused a big file."), tryEmail: true))
        case 429:
            return .failure(Failure(said ?? tr("Too many maps have been sent from here today. Try again tomorrow, or email it.",
                                               comment: "Submit to gallery: the function's rate limit."), tryEmail: true))
        case 400..<500:
            return .failure(Failure(said ?? tr("The gallery's queue turned it down (\(String(status))).", comment: "Submit to gallery: an error. %@ is the HTTP status.")))
        default:
            return .failure(Failure(tr("The gallery's queue isn't answering just now (\(String(status))). Try again later, or email the map.",
                                       comment: "Submit to gallery: the function failed. %@ is the HTTP status."), tryEmail: true))
        }
    }
}
