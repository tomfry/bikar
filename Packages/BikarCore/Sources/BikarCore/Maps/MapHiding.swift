import Foundation

// Reporting and hiding maps riders add (App Store rule 1.2; AGENTS.md, "Hidden maps"). A rider hides a map by its ID,
// so every copy of that file is hidden; the maintainers' signed hide list can name maps too (`HideList.maps`).
// Reporting sends nothing by itself: the report is kept on the device and written out as an email for the rider to send.

/// Why a rider reports a map.
public enum MapReportReason: String, Codable, CaseIterable, Sendable, Identifiable {
    case offensive
    case copied
    case broken

    public var id: String { rawValue }

    /// The English, for the email to Bikar's support (read by the maintainers, whatever the rider's language).
    public var name: String {
        switch self {
        case .offensive: "Offensive pictures or text"
        case .copied: "Copied from elsewhere"
        case .broken: "Broken"
        }
    }

    /// Its words on screen, in the rider's language.
    public var title: String {
        switch self {
        case .offensive: tr("Offensive pictures or text", comment: "Reporting a map: why. A dialog's button. Short.")
        case .copied: tr("Copied from elsewhere", comment: "Reporting a map: it copies someone else's work. A dialog's button. Short.")
        case .broken: tr("Broken", comment: "Reporting a map: it doesn't work. A dialog's button. Short.")
        }
    }
}

/// The email a report is written as: to Bikar's support address, with the map's name, author, ID and the reason.
public enum MapReportMail {
    public static let address = "support@bikar.app"

    public static func subject(name: String, reason: MapReportReason) -> String {
        "Map report: \(name) (\(reason.name.lowercased()))"
    }

    public static func body(name: String, author: String, id: String, reason: MapReportReason) -> String {
        """
        I'm reporting a map in Bikar.

        Map: \(name)
        By: \(author)
        Map ID: \(id)
        Reason: \(reason.name)

        What's wrong with it (optional):

        """
    }

    /// A `mailto:` link with the subject and body filled in, every character but the unreserved ones percent-encoded
    /// (so a map's name with `&` in it stays in the body).
    public static func url(name: String, author: String, id: String, reason: MapReportReason) -> URL? {
        let s = "mailto:\(address)?subject=\(escape(subject(name: name, reason: reason)))&body=\(escape(body(name: name, author: author, id: id, reason: reason)))"
        return URL(string: s)
    }

    private static func escape(_ s: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}
