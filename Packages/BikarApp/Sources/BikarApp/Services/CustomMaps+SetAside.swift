import Foundation

extension CustomMaps {
    /// `failure` is about a map Bikar has set aside (it kept stopping Bikar as it loaded), not one being added: the
    /// screens that show it say so in its heading.
    public var failureIsSetAside: Bool {
        guard let failure else { return false }
        return hidden.contains { $0.setAsideBy != nil && failure.contains($0.name) }
    }
}
