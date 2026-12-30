import BikarCore
import BikarWorld

/// The shape of your own helmet, and the bike you ride, by your rider key as everyone you ride with works it out (`HelmetShape`, `RiderLook.mount`):
/// on the road, on the Kit page and on the podium. The road helmet and the aero frame until you have a key.
@MainActor public enum MyHelmet {
    public private(set) static var shape = HelmetShape.road

    /// Your ID as others know it; nil until you have a key.
    private(set) static var id: String?

    static func use(_ identity: Identity?) { use(id: identity?.publicKey.hex) }

    static func use(id key: String?) {
        id = key
        shape = id.map { .of(id: $0) } ?? .road
    }

    /// Your helmet, build and bike, on a look of yours.
    public static func dress(_ look: inout RiderLook) {
        look.helmetShape = shape
        look.build = .of(shape)
        if let id { look.mount(id: id) }
    }
}
