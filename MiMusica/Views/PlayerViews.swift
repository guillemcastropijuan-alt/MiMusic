import SwiftUI

extension View {
    /// Barra del reproductor encima de las pestañas
    func withMiniPlayer() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerView() }
    }
}

struct MiniPlayerView: View {
    @Environment(PlayerManager.self) private var player
    @State private var showFull = false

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
            .onTapGesture { showFull = true }
            .sheet(isPresented: $showFull) { NowPlayingView() }
        }
    }
}

struct NowPlayingView: View {
    @Environment(PlayerManager.self) private var player
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false
    @State private var showAddToPlaylist = false
    @AppStorage("showLyrics") private var showLyrics = false
    @State private var showQueue = false

    var body: some View {
        let song = player.current
        let time = player.currentTime
        let total = max(player.duration, 1)
        let shown = isScrubbing ? scrubValue : min(time, total)

        VStack(spacing: 22) {
            if showLyrics, let song {
                LyricsPanel(song: song)
            } else {
                Spacer(minLength: 0)

                ArtworkView(song: song, cornerRadius: 18)
                    .frame(maxWidth: 340)
                    .shadow(color: .black.opacity(0.3), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.86)
                    .animation(.spring(duration: 0.45), value: player.isPlaying)

                Spacer(minLength: 0)
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(song?.title ?? "Nada sonando").font(.title2.bold()).lineLimit(1)
                    Text(song?.artist ?? "").font(.title3).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if song != nil {
                    HStack(spacing: 18) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) { showLyrics.toggle() }
                        } label: {
                            Image(systemName: showLyrics ? "quote.bubble.fill" : "quote.bubble")
                                .font(.title2)
                                .foregroundStyle(showLyrics ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        }
                        Button { showQueue = true } label: {
                            Image(systemName: "list.bullet").font(.title2)
                        }
                        Button { showAddToPlaylist = true } label: {
                            Image(systemName: "text.badge.plus").font(.title2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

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
                    Text("-" + max(total - shown, 0).mmss)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            HStack {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(player.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(.largeTitle)
                }
                Spacer()
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 76))
                }
                Spacer()
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.largeTitle)
                }
                Spacer()
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
            }
            .font(.title2)
            .buttonStyle(.plain)

            RoutePicker().frame(width: 44, height: 44)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 16)
        .background {
            ZStack {
                if let song, let image = ArtworkCache.shared.image(for: song) {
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
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showAddToPlaylist) {
            if let song { AddToPlaylistSheet(songIDs: [song.id]) }
        }
        .sheet(isPresented: $showQueue) { QueueView() }
    }
}
