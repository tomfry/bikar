import SwiftUI
import BikarCore

/// The map in 3D from its working files, for another mode to embed (Look's live preview): a rider's-eye view at
/// `lap` (a fraction of `route`'s lap; default the studio's route or the first, 0.05), still, with no controls of its
/// own. It's Street View's own world (`StreetSession`), so switching between them doesn't build it again, and it follows
/// the map's changes a moment after each one: only the sky, light and fog when only those changed in theme.json, only
/// the models when only the placements did, otherwise the whole world (the old one stays on screen until the new one's
/// ready). It shows the map's own time of day, whatever Street View is set to.
struct MapPreview3D: View {
    let project: MapProject
    var route: String? = nil
    var lap: Double? = nil
    @Environment(Studio.self) private var studio: Studio?
    @State private var session: StreetSession?
    @State private var id = UUID()

    init(project: MapProject, route: String? = nil, lap: Double? = nil) {
        self.project = project
        self.route = route
        self.lap = lap
    }

    var body: some View {
        ZStack {
            Color.black
            if let session {
                StreetCanvasView(session: session, interactive: false)
                if let problem = session.problem, session.stage == nil {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding()
                } else if session.stage == nil || session.building {
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(session.buildStage.isEmpty ? "Building" : session.buildStage).font(.caption)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .padding(8)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Preview of the map in 3D")
        .onAppear {
            let s = StreetSession.session(for: project)
            session = s
            aim(s)
            s.appear()
        }
        .onDisappear {
            guard let session, session.previewOwner == id else { return }
            session.preview = nil
            session.previewOwner = nil
        }
        .onChange(of: project.revision) { session?.refresh() }
        .onChange(of: lap) { if let session { aim(session) } }
        .onChange(of: route) { if let session { aim(session) } }
    }

    private func aim(_ s: StreetSession) {
        let r = route ?? studio?.routeID
        StreetSession.log("preview: route \(r ?? "any"), lap \(lap ?? 0.05) (session's route \(s.routeID ?? "none"))")
        s.preview = (r, lap ?? 0.05)
        s.previewOwner = id
        if let r, r != s.routeID, s.stage == nil || s.routes.contains(where: { $0.id == r }) { s.routeID = r }
    }
}
