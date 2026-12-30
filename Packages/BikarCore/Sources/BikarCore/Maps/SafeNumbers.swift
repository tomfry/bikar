import Foundation

/// Numbers from someone else's file. `Int(x)` stops the app when `x` doesn't fit, and JSON allows any number up to about
/// 1.8e308, so a number read from a map, a gallery or anything else from outside goes through here, in messages too.
extension Int {
    /// `x` without its fraction, as `Int(x)` gives it; the nearest whole number there is when it doesn't fit, and 0 for
    /// what isn't a number.
    public init<F: BinaryFloatingPoint>(clamped x: F) {
        if let whole = Int(exactly: x.rounded(.towardZero)) { self = whole } else { self = x.isNaN ? 0 : x > 0 ? .max : .min }
    }
}
