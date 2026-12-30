import Foundation

/// Bikar's own look as data (AGENTS.md, "What `base:` means"): `Content/Base`, laid out as a map's folder is, so one
/// reader reads both. Its models sit in `models/`, in folders by kind (`models/trees-and-plants/pine.obj`, with
/// `catalog.json` beside them); its books (`materials.json`, `crowds.json`, `flocks.json`, `furniture.json`, `herds.json`,
/// `houses.json`, `outfits.json`) and `theme.json` at its top; its textures in `textures/`. A map reaches it with `base:`.
///
/// This is the one place its layout is written down: the app, Bikar Maps, Bikar Models, the command-line tool and the
/// tests all find it from here, in the checkout's `Content` or in an app's resources alike.
public enum BaseFolder {
    /// Its folder in `Content`, and in the app's resources.
    public static let name = "Base"
    /// Its models' folder, under the resources.
    public static let models = name + "/models"
    /// Its textures' folder, under the resources (`base:<name>.png`).
    public static let textures = name + "/textures"

    /// The folder itself, in a `Content` or an app's resources.
    public static func url(in resources: URL) -> URL { resources.appendingPathComponent(name, isDirectory: true) }

    /// Its models' folder, in a `Content` or an app's resources.
    public static func models(in resources: URL) -> URL { resources.appendingPathComponent(models, isDirectory: true) }

    /// A book at its top (`materials.json`, `herds.json`…), in a `Content` or an app's resources.
    public static func book(_ file: String, in resources: URL) -> URL { url(in: resources).appendingPathComponent(file) }
}
