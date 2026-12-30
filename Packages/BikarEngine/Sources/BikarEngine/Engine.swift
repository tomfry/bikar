import Foundation
import BikarModelKit

/// The engine, ready to draw. `start` connects the models' reader (BikarModelKit) to the engine's pictures, so a
/// model's projected textures take their pictures' own colours. The apps call it at launch; the engine calls it again
/// wherever it builds a world's materials, so it's never missed.
public enum Engine {
    public static func start() { _ = started }

    private static let started: Void = {
        ModelTextures.means.withLock { $0 = { library, texture in MapTextures.mean(library, texture) } }
    }()
}
