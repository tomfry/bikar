import SwiftUI
import BikarCore
import BikarApp

private let spotifyGreen = Color(hex: 0x1ED760)

/// Now playing on Spotify with transport controls. Works mid-ride: the ride keeps running underneath.
struct SpotifyMiniPlayer: View {
    @Environment(AppModel.self) private var app
    var compact = true
    /// On the ride screen it can shrink to a small bubble so it doesn't cover the riders' chat.
    var collapsible = false
    @AppStorage("bikar.spotify.collapsed") private var collapsed = false
    @State private var showPlaylists = false

    var body: some View {
        if collapsible && collapsed { bubble } else { player }
    }

    /// Minimised: album art and play/pause in a small pill at the side. Tap the art to open it again.
    private var bubble: some View {
        let sp = app.spotify
        let playing = sp.now?.isPlaying ?? false
        return HStack(spacing: 6) {
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Button { withAnimation(.snappy) { collapsed = false } } label: {
                    AsyncImage(url: sp.now?.artwork) { $0.resizable().scaledToFill() } placeholder: {
                        Image(systemName: "music.note").foregroundStyle(spotifyGreen)
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(spotifyGreen, lineWidth: 2))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Show Spotify")
                .accessibilityIdentifier("spotifyExpand")
                if sp.needsWake {
                    Button { sp.wake() } label: { Image(systemName: "power").font(.system(size: 13, weight: .heavy)).frame(width: 30, height: 30) }
                        .buttonStyle(.borderless).foregroundStyle(spotifyGreen)
                } else {
                    Button { sp.togglePlay() } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13, weight: .heavy)).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.borderless).foregroundStyle(.white)
                    Button { sp.next() } label: { Image(systemName: "forward.fill").font(.system(size: 12, weight: .heavy)).frame(width: 26, height: 30) }
                        .buttonStyle(.borderless).foregroundStyle(.white)
                }
            }
            .padding(4)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .overlay(Capsule().strokeBorder(spotifyGreen.opacity(0.5), lineWidth: 1))
        }
    }

    @ViewBuilder private var player: some View {
        let sp = app.spotify
        let playing = sp.now?.isPlaying ?? false
        let art: CGFloat = compact ? 38 : 52
        HStack(spacing: 10) {
            AsyncImage(url: sp.now?.artwork) { img in
                img.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(Theme.faint)
                    .overlay(Image(systemName: "music.note").foregroundStyle(spotifyGreen))
            }
            .frame(width: art, height: art)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                Text(sp.now?.title ?? (sp.isConnected ? tr("Nothing playing") : tr("Spotify not connected")))
                    .font(Theme.body(compact ? 13 : 15, .bold)).foregroundStyle(.white).lineLimit(2)
                Text(sp.lastError ?? sp.now?.artist ?? tr("Tap the list to pick a playlist"))
                    .font(Theme.body(11, .medium))
                    .foregroundStyle(sp.lastError != nil ? Theme.orange : Theme.dim)
                    .lineLimit(sp.lastError != nil ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if sp.needsWake {
                Button { sp.wake() } label: {
                    Label("WAKE", systemImage: "power").font(Theme.mono(12, .heavy))
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(spotifyGreen)).foregroundStyle(.black)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("spotifyWake")
            } else {
                control("backward.fill") { sp.previous() }
                control(playing ? "pause.fill" : "play.fill", big: true) { sp.togglePlay() }
            }
            control("forward.fill") { sp.next() }
            control("music.note.list") { showPlaylists = true }
            if collapsible {
                control("chevron.down") { withAnimation(.snappy) { collapsed = true } }
                    .accessibilityLabel("Minimise Spotify")
                    .accessibilityIdentifier("spotifyCollapse")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(spotifyGreen.opacity(0.55), lineWidth: 1))
        .sheet(isPresented: $showPlaylists) {
            NavigationStack { PlaylistPicker() }
                .macScaled()
                .presentationDetents([.medium, .large])
                .sheetSizing(page: false)
                .presentationBackground(Theme.bg)
        }
    }

    private func control(_ symbol: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 20 : 15, weight: .bold))
                .frame(width: big ? 38 : 30, height: 38)
                .foregroundStyle(big ? .black : .white)
                .background(Circle().fill(big ? spotifyGreen : .clear))
        }
        .buttonStyle(.borderless)
    }
}

struct PlaylistPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let sp = app.spotify
        List {
            if sp.playlists.isEmpty {
                Text(sp.lastError ?? tr("Loading your playlists…")).foregroundStyle(Theme.dim)
            }
            ForEach(sp.playlists) { p in
                Button {
                    sp.play(p)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: p.image) { $0.resizable().scaledToFill() } placeholder: { Theme.faint }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading) {
                            Text(p.name).font(Theme.body(15)).foregroundStyle(.white)
                            if let n = p.tracks { Text("\(n) tracks").font(Theme.body(11)).foregroundStyle(Theme.dim) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Play on Spotify")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { await sp.loadPlaylists() }
    }
}
