import Foundation
import BikarCore
import BikarModelKit

/// Finding the models' files. Nothing here keeps anything, so it runs on any thread.
enum ModelFiles {
    /// Every model there is: yours, Bikar's own, and the app's exported from its code.
    static func entries(authored folder: URL, generated: URL?) -> [Entry] {
        var found = Catalog.yours(ModelsSource.yours) + Catalog.entries(authored: folder, generated: generated)
        // Ultra's detailed versions (`.hi.obj`; a rider's `-hi.usdz`), the first level where a model has one.
        let hi = Set(ModelFolder(BaseFolder.models(in: ModelsSource.content)).files.keys.filter { $0.hasSuffix(".hi.obj") })
        for i in found.indices where !found[i].lods.contains("-hi") && !found[i].isYours {
            let e = found[i]
            let has = e.isRider ? FileManager.default.fileExists(atPath: e.url("-hi").path) : hi.contains(e.file + ".hi.obj")
            if has { found[i].lods.insert("-hi", at: 0) }
        }
        return found
    }

    /// The file a model is shown from at a level: its USDZ, or its OBJ when that's asked for or there's no USDZ (Ultra's
    /// `.hi.obj`).
    static func url(_ entry: Entry, lod: String, obj: Bool) -> URL {
        if !entry.isRider, obj || !FileManager.default.fileExists(atPath: entry.url(lod).path), let twin = twin(entry, lod: lod) { return twin.url }
        return entry.url(lod)
    }

    /// The model's OBJ file at the open level, and its folder's materials.json: in the base's folder or a map's.
    static func twin(_ entry: Entry, lod: String) -> (url: URL, materials: URL)? {
        let level = lod.isEmpty ? "" : "." + lod.dropFirst()
        if entry.isYours {
            return (entry.folder.appendingPathComponent(entry.file + level + ".obj"), YourModels.materials(in: ModelsSource.yours))
        }
        let resources = ModelsSource.content
        // The base's, in its folders by kind (`ModelFolder`), its materials.json at the top.
        if let url = ModelFolder(BaseFolder.models(in: resources)).files[entry.file + level + ".obj"] {
            return (url, BaseFolder.book("materials.json", in: resources))
        }
        let maps = resources.appendingPathComponent("Maps")
        for map in ((try? FileManager.default.contentsOfDirectory(atPath: maps.path)) ?? []).sorted() {
            let url = maps.appendingPathComponent(map).appendingPathComponent("models").appendingPathComponent(entry.file + level + ".obj")
            if FileManager.default.fileExists(atPath: url.path) { return (url, maps.appendingPathComponent(map).appendingPathComponent("materials.json")) }
        }
        return nil
    }

    static func modified(_ url: URL?) -> Date? {
        guard let url else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// The folder of models a model's OBJ files are in: Bikar's own (`base:`), or a built-in map's. Nil for one with no OBJ
    /// file (the app's own, exported from its code) and for one already in Your Models.
    static func copySource(_ entry: Entry) -> ModelCopy.Folder? {
        guard !entry.isYours else { return nil }
        let resources = ModelsSource.content
        if ModelFolder(BaseFolder.models(in: resources)).files[entry.file + ".obj"] != nil { return .disk(BaseFolder.url(in: resources)) }
        let maps = resources.appendingPathComponent("Maps")
        for map in ((try? FileManager.default.contentsOfDirectory(atPath: maps.path)) ?? []).sorted() {
            let dir = maps.appendingPathComponent(map)
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("models/" + entry.file + ".obj").path) { return .disk(dir) }
        }
        return nil
    }
}

/// Where Bikar's own models, materials and textures are read from: the source checkout this app was built from (its
/// `Content`, so a model saved there reloads at once, and Rebuild in Blender can run its scripts), or, on a Mac without
/// it (the download from bikar.app), the copy of `Content/Base` built into the app.
enum ModelsSource {
    /// The checkout: this file is in its Tools/ModelViewer.
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// Whether the checkout is here, with Bikar's models in it.
    static let inCheckout = FileManager.default.fileExists(atPath: BaseFolder.models(in: repo.appendingPathComponent("Content")).path)
    /// Your Models: ~/Documents/Bikar Models (`YourModels`), or the folder `-yours <folder>` gives (the tests' and shots').
    static let yours: URL = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-yours"), i + 1 < args.count { return URL(fileURLWithPath: args[i + 1], isDirectory: true) }
        return YourModels.folder
    }()
    /// A `Content`, or the app's resources: either holds `Base/` (`BaseFolder`).
    static let content: URL = {
        let url = inCheckout ? repo.appendingPathComponent("Content") : (Bundle.main.resourceURL ?? repo.appendingPathComponent("Content"))
        FileHandle.standardError.write(Data("Bikar Models: models from \(url.path)\n".utf8))
        return url
    }()
}
