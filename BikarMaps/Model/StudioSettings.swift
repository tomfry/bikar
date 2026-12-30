import Foundation
import BikarCore

/// The app's settings (Settings…): your name as a map's author. Your signing key is `AuthorKey`'s, in the Keychain.
enum StudioSettings {
    private static let authorKey = "maps.author.name"

    /// The name you gave in Settings, as written ("" if none).
    static var savedAuthorName: String {
        get { UserDefaults.standard.string(forKey: authorKey) ?? "" }
        set {
            let t = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { UserDefaults.standard.removeObject(forKey: authorKey) } else { UserDefaults.standard.set(t, forKey: authorKey) }
        }
    }

    /// The name new maps are made with (map.json's `author.name`): yours if it's a valid author's name, otherwise
    /// "Your Name", for you to change. Never empty.
    static var authorName: String {
        let n = savedAuthorName
        return !n.isEmpty && authorNameProblem(n) == nil ? n : "Your Name"
    }

    /// Whether you've given a name in Settings.
    static var hasAuthorName: Bool { !savedAuthorName.isEmpty }

    /// What's wrong with `name` as an author's name (2–16 characters, a rider-style name, nothing rude), or nil.
    static func authorNameProblem(_ name: String) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        // As map.json's check reads it (MapValidation's header).
        switch NameRules.check(t) {
        case nil: return nil
        case .reserved?: return "That name is kept for Bikar's own maps."
        case .offensive? where !MapText.isOffensive(t, whole: true): return nil
        case let problem?: return problem.message
        }
    }
}
