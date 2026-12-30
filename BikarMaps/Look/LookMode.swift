import SwiftUI
import BikarCore

/// The Look mode: how the map looks and who rides it. A list of its parts down the side (the theme, the zones'
/// looks, textures, materials, models, Your Models, Bikar's own models, skins and the cast), the chosen one's editor beside it, and
/// for the theme and zones a live preview.
///
/// For screenshots: `-maps-look-tab <theme|zones|textures|materials|models|yours|catalogue|skins|cast>` opens a tab,
/// `-maps-look-select <what>` selects in it (a zone's number, a texture's file name, a model's, a skin's or a rider's
/// number), `-maps-look-preview quick` shows the quick look rather than the map in 3D.
struct LookMode: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @State private var state: LookState

    init(project: MapProject) {
        self.project = project
        _state = State(initialValue: LookState.of(project))
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: Binding(get: { state.tab }, set: { if let t = $0 { state.tab = t } })) {
                Section("Look") {
                    ForEach([LookState.Tab.theme, .zones, .textures, .materials]) { row($0) }
                }
                Section("Models") {
                    ForEach([LookState.Tab.models, .yours, .catalogue]) { row($0) }
                }
                Section("Riders") {
                    ForEach([LookState.Tab.skins, .cast]) { row($0) }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 180)
            Divider()
            Group {
                switch state.tab {
                case .theme: LookThemeEditor(project: project, state: state)
                case .zones: ZonesEditor(project: project, state: state)
                case .textures: TexturesEditor(project: project, state: state)
                case .materials: MaterialsEditor(project: project, state: state)
                case .models: ModelsEditor(project: project, state: state)
                case .yours: YourModelsView(project: project, state: state)
                case .catalogue: CatalogueView(project: project, state: state)
                case .skins: SkinsEditor(project: project, state: state)
                case .cast: CastEditor(project: project, state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            applyLaunchFlags()
            takeFocus()
        }
        .onChange(of: studio.focus) { takeFocus() }
        .onChange(of: state.tab) { state.commitAll() }
        .onDisappear { state.commitAll() }
    }

    private func row(_ t: LookState.Tab) -> some View {
        Label(t.title, systemImage: t.symbol)
            .badge(count(t))
            .help(t.help)
            .tag(t)
    }

    /// How many of each the map has, for the list's badges.
    private func count(_ t: LookState.Tab) -> Int {
        let files = project.files.keys
        switch t {
        case .zones: return project.report?.theme?.zones.count ?? 0
        case .textures: return files.filter { if case .texture? = MapWad.kind(of: $0) { true } else { false } }.count
        case .materials: return LookModels.materials(project.files).materials.count
        case .models: return Set(files.compactMap { if case .model(let n, _)? = MapWad.kind(of: $0) { MapWad.family(n) } else { nil } }).count
        case .skins: return files.filter { if case .skin? = MapWad.kind(of: $0) { true } else { false } }.count
        case .cast: return project.report?.cast.count ?? 0
        case .theme, .yours, .catalogue: return 0
        }
    }

    /// Opens what another mode asked to show here (Check's "Show": a file and where in it).
    private func takeFocus() {
        guard studio.mode == .look, let path = studio.focus?.path else { return }
        if state.show(path: path) { studio.focus = nil }
    }

    private static var flagsApplied = false
    private func applyLaunchFlags() {
        guard !Self.flagsApplied else { return }
        Self.flagsApplied = true
        let d = UserDefaults.standard
        if let t = d.string(forKey: "maps-look-tab").flatMap(LookState.Tab.init(rawValue:)) { state.tab = t }
        // `-maps-look-place <ref>` (with `-maps-look-place-in street`): "Place on the Map", as its menu does it.
        if let ref = d.string(forKey: "maps-look-place") {
            let mode: WorkspaceMode = d.string(forKey: "maps-look-place-in") == "street" ? .street : .plan
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PlaceMenu.place(ref, in: mode, studio: studio) }
        }
        if let s = d.string(forKey: "maps-look-select") {
            switch state.tab {
            case .zones: state.zone = Int(s)
            case .textures: state.texture = s.hasSuffix(".png") ? s : s + ".png"
            case .materials: state.material = s
            case .models: state.model = s
            case .yours: state.yourModel = s
            case .catalogue: state.baseModel = s
            case .skins: state.skin = s
            case .cast:
                if s == "crowd" { state.showCrowd = true } else { state.rider = Int(s) }
            case .theme: break
            }
        }
    }
}
