import Foundation
import simd

/// A model placed in a chunk's meshes, as the scenes and the villages place the base's and the maps' models (the
/// people, the dog, the tractor, the island's car): from its file (`ModelLibrary`), its lit faces in `props` and what
/// glows in `glow`. The models made in Blender (Tools/models) are OBJ files like any other.
public enum ModelAsset {
    /// The material names the Blender files gave the people's parts, as the files' tints: what the scenes recolour
    /// (`shirt`, `trousers`), and the crowd sets per spectator from outfits.json.
    public static let slots: [String: String] = [
        "shirt": "clothes", "shirt_b": "clothes-stripe", "arm_shirt": "clothes-sleeve", "trousers": "clothes-legs",
        "trousers_b": "clothes-shins", "shoes": "clothes-shoes", "skin": "skin", "face": "skin-face", "arm_skin": "skin-forearm", "arm_hand": "skin-hand",
        "hair": "hair",
    ]

    /// Copies the model `ref` (`base:man`, `velora:velora-car`; a bare name is the base's) into a chunk's meshes,
    /// standing on `p` and facing along `yaw` (front towards -z before turning), `far` its light version where it has
    /// one. `colours` repaints its parts by name (`shirt`, `trousers`, `paint`: the tints they are in the file). Does
    /// nothing if there's no such model.
    public static func place(_ ref: String, far: Bool = false, _ props: inout MeshData, _ glow: inout MeshData,
                      _ p: SIMD3<Float>, yaw: Float, scale: Float = 1, colours: [String: SIMD3<Float>] = [:]) {
        let ref = ref.contains(":") ? ref : "base:" + ref
        guard let model = (far ? ModelLibrary.model(ref, .far) : nil) ?? ModelLibrary.model(ref) else { return }
        var tints: [String: SIMD3<Float>] = [:]
        for (k, v) in colours { tints[slots[k] ?? k] = v }
        var sway = MeshData()
        model.append(&props, &glow, sway: &sway, .place(p, yaw: yaw, scale: scale), tints: tints)
    }
}
