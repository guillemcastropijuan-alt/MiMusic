import SwiftUI

/// Barra pequeña del reproductor (abajo, en todas las pestañas menos Reproduciendo)
struct MiniPlayerView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        if let song = player.current {
            HStack(spacing: 12) {
                ArtworkView(song: song, size: 42, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 40, height: 40)
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 36, height: 40)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .onTapGesture { router.tab = .nowPlaying }
        }
    }
}

/// Pestaña Reproduciendo. Toca la carátula para ver la letra (y vuelve tocando el botón de letra).
struct NowPlayingView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false
    @State private var showAddToPlaylist = false
    @State private var showSleepTimer = false
    @AppStorage("showLyrics") private var showLyrics = false

    var body: some View {
        if let song = player.current {
            playerBody(song)
        } else {
            ContentUnavailableView {
                Label("No suena nada", systemImage: "music.note")
            } description: {
                Text("Elige una canción en Álbumes, Artistas o Listas.")
            } actions: {
                Button("Ir a Álbumes") { router.tab = .albums }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func toggleLyrics() {
        withAnimation(.easeInOut(duration: 0.25)) { showLyrics.toggle() }
    }

    @ViewBuilder
    private func playerBody(_ song: Song) -> some View {
        let time = player.currentTime
        let total = max(player.duration, 1)
        let shown = isScrubbing ? scrubValue : min(time, total)
        let isFavorite = library.isFavorite(song)

        VStack(spacing: 18) {
            // Carátula o letra
            Group {
                if showLyrics {
                    LyricsPanel(song: song, onTapBackground: toggleLyrics)
                } else {
                    VStack {
                        Spacer(minLength: 0)
                        ArtworkView(song: song, cornerRadius: 14)
                            .frame(maxWidth: 360)
                            .shadow(color: .black.opacity(0.3), radius: 24, y: 12)
                            .scaleEffect(player.isPlaying ? 1 : 0.9)
                            .animation(.spring(duration: 0.45), value: player.isPlaying)
                            .onTapGesture { toggleLyrics() }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            // Título
            VStack(spacing: 4) {
                Text(song.title).font(.title2.bold()).lineLimit(1)
                Text(song.artist).font(.body).foregroundStyle(.secondary).lineLimit(1)
                Text(song.album).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .multilineTextAlignment(.center)

            // Acciones (como Musicolet)
            HStack(spacing: 22) {
                Button { library.toggleFavorite(song) } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
                Button { toggleLyrics() } label: {
                    Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .foregroundStyle(showLyrics ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
                Button { showAddToPlaylist = true } label: {
                    Image(systemName: "text.badge.plus")
                }
                Button { router.tab = .queue } label: {
                    Image(systemName: "list.bullet")
                }
                Button { showSleepTimer = true } label: {
                    Image(systemName: player.sleepTimerActive ? "moon.zzz.fill" : "moon.zzz")
                        .foregroundStyle(player.sleepTimerActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
                Spacer()
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
            }
            .font(.title3)
            .buttonStyle(.plain)

            // Barra de tiempo
            VStack(spacing: 4) {
                Slider(value: Binding(get: { shown }, set: { scrubValue = $0 }),
                       in: 0...total,
                       onEditingChanged: { editing in
                           if editing {
                               scrubValue = time
                               isScrubbing = true
                           } else {
                               player.seek(to: scrubValue)
                               isScrubbing = false
                           }
                       })
                HStack {
                    Text(shown.mmss)
                    Spacer()
                    Text(total.mmss)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // Controles
            HStack {
                RoutePicker().frame(width: 36, height: 36)
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.end.fill").font(.largeTitle)
                }
                Spacer()
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 52))
                        .frame(width: 70, height: 70)
                }
                Spacer()
                Button { player.next() } label: {
                    Image(systemName: "forward.end.fill").font(.largeTitle)
                }
                Spacer()
                Color.clear.frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background {
            ZStack {
                if let image = ArtworkCache.shared.image(for: song) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 60)
                        .opacity(0.7)
                }
                Rectangle().fill(.ultraThinMaterial)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheet()
        }
    }
}
