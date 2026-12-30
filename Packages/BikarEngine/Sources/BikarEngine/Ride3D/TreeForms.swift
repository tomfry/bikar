import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// Which tree of its kind stands at a spot. A kind has several forms (`ForestBook.forms`, Base/forests.json: an old one
/// forking low, a young upright one, one leaning), each a model of its own, so an avenue or a wood isn't one tree over and
/// over. The form goes by where the tree stands and nothing else, so its versions near and far are the same tree, and so
/// are everybody's.
enum TreeForms {
    private static let known = LockedBox<[String: [String]]>([:])

    /// The base's tree `name` and its other forms (those the base has), its own first; `name` alone for one without any.
    static func of(_ name: String) -> [String] {
        if let hit = known.withLock({ $0[name] }) { return hit }
        let made = [name] + (Forests.book?.forms[name] ?? []).filter { ModelLibrary.model("base:" + $0, exactly: .near) != nil }
        known.withLock { $0[name] = made }
        return made
    }

    /// The same for a placed model's reference (`base:pine`); a map's own models have none.
    static func ofRef(_ ref: String) -> [String] {
        guard ref.hasPrefix("base:") else { return [ref] }
        return of(String(ref.dropFirst(5))).map { "base:" + $0 }
    }

    /// 0–1 for a spot (metres), to a quarter of a metre: neighbours' have nothing to do with each other.
    static func roll(_ p: SIMD2<Float>) -> Float {
        Float(Noise.hash(Int32((p.x * 4).rounded(.down)), Int32((p.y * 4).rounded(.down)), 0x7F0_4A11) >> 8 & 0xFFFF) / 65536
    }

    /// Another roll out of one already made for a tree, so that nothing else about it changes.
    static func again(_ roll: Float) -> Float {
        let x = abs(roll) * 977.31 + 0.137
        return x - x.rounded(.down)
    }

    static func pick<T>(_ forms: [T], _ roll: Float) -> T { forms[min(max(Int(roll * Float(forms.count)), 0), forms.count - 1)] }
}
