import SwiftUI
import MediaPlayer

/// Barra pequeña del reproductor (abajo, en todas las pestañas menos Reproduciendo)
struct MiniPlayerView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @Environment(LibraryStore.self) private var library
    @Environment(\.skin) private var skin
    @Environment(\.isPlayerSheet) private var isSheet

    var body: some View {
        if let song = player.current {
            let progress = player.duration > 0 ? min(1, player.currentTime / player.duration) : 0
            Group {
                switch skin.mini {
                case .card: card(song, progress: progress)
                case .spotify: spotify(song, progress: progress)
                case .pill: pill(song)
                case .flat: flat(song, progress: progress)
                case .round: round(song, progress: progress)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { router.openNowPlaying() }
        }
    }

    private var playPause: some View {
        Button { player.togglePlayPause() } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.title2)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 42, height: 42)
        }
    }

    private var nextButton: some View {
        Button { player.next() } label: {
            Image(systemName: "forward.fill")
                .font(.title3)
                .frame(width: 36, height: 42)
        }
    }

    // MARK: Original
    private func card(_ song: Song, progress: Double) -> some View {
        let tint = ArtworkColors.shared.color(for: song)
        return HStack(spacing: 12) {
            ArtworkView(song: song, size: 44, cornerRadius: 8)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: song.title, font: .subheadline.weight(.semibold))
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            playPause
            nextButton
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                tint.opacity(0.28)
            }
        }
        .overlay(alignment: .bottom) {
            // Progreso de la canción
            GeometryReader { geo in
                Capsule()
                    .fill(Color.primary.opacity(0.7))
                    .frame(width: geo.size.width * progress, height: 2)
            }
            .frame(height: 2)
            .padding(.horizontal, 14)
            .padding(.bottom, 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    // MARK: Tipo Spotify: tarjeta del color de la carátula, corazón y raya de progreso abajo
    private func spotify(_ song: Song, progress: Double) -> some View {
        let tint = ArtworkColors.shared.color(for: song)
        let fav = library.isFavorite(song)
        return HStack(spacing: 10) {
            ArtworkView(song: song, size: 40, cornerRadius: 4)
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: song.title, font: .footnote.weight(.bold))
                Text(song.artist).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { library.toggleFavorite(song) } label: {
                Image(systemName: fav ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(fav ? Color.green : .white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 36, height: 40)
            }
            playPause
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.leading, 7)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(tint.blended(0.55, over: .black))
        .overlay(alignment: .bottom) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.25))
                    Rectangle().fill(.white).frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    // MARK: Tipo Apple Music: cápsula de cristal flotante
    private func pill(_ song: Song) -> some View {
        HStack(spacing: 10) {
            ArtworkView(song: song, size: 38, cornerRadius: 19)
            MarqueeText(text: song.title, font: .subheadline.weight(.medium))
            Spacer(minLength: 0)
            playPause
            nextButton
        }
        .buttonStyle(.plain)
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 4)
        .padding(.horizontal, 22)
        .padding(.bottom, 8)
    }

    // MARK: Tipo Musicolet: barra plana de lado a lado, con anterior/siguiente
    private func flat(_ song: Song, progress: Double) -> some View {
        HStack(spacing: 10) {
            ArtworkView(song: song, size: 42, cornerRadius: 2)
            VStack(alignment: .leading, spacing: 0) {
                MarqueeText(text: song.title, font: .subheadline.weight(.semibold))
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { player.previous() } label: {
                Image(systemName: "backward.end.fill").font(.body).frame(width: 34, height: 42)
            }
            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.body)
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(.tint))
            }
            Button { player.next() } label: {
                Image(systemName: "forward.end.fill").font(.body).frame(width: 34, height: 42)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground))
        .overlay(alignment: .top) {
            GeometryReader { geo in
                Rectangle().fill(.tint).frame(width: geo.size.width * progress)
            }
            .frame(height: 2)
        }
    }

    // MARK: Vinilo: un disco que gira y un anillo de progreso
    private func round(_ song: Song, progress: Double) -> some View {
        HStack(spacing: 12) {
            SpinningDisc(song: song, size: 46, spinning: player.isPlaying)
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: song.title, font: .subheadline.weight(.bold))
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { player.togglePlayPause() } label: {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                    Circle().trim(from: 0, to: progress)
                        .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 40, height: 40)
            }
            nextButton
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
}

/// Carátula redonda como un disco, con agujero, que gira mientras suena
struct SpinningDisc: View {
    let song: Song
    let size: CGFloat
    let spinning: Bool
    @State private var angle: Double = 0
    @State private var start = Date()

    var body: some View {
        // (empieza contando desde que aparece)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !spinning)) { tl in
            disc
                .rotationEffect(.degrees(rotation(at: tl.date)))
        }
        .onChange(of: spinning) { _, on in
            if on { start = Date() } else { angle += Date().timeIntervalSince(start) * 36 }
        }
    }

    private func rotation(at date: Date) -> Double {
        spinning ? angle + date.timeIntervalSince(start) * 36 : angle
    }

    private var disc: some View {
        ZStack {
            Circle().fill(Color(white: 0.08))
            // Surcos
            ForEach(0..<3, id: \.self) { i in
                Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
                    .padding(size * (0.04 + CGFloat(i) * 0.05))
            }
            ArtworkView(song: song, size: size * 0.62, cornerRadius: size)
            Circle().fill(Color(uiColor: .systemBackground)).frame(width: size * 0.08, height: size * 0.08)
        }
        .frame(width: size, height: size)
        .drawingGroup()
    }
}

/// Pestaña Reproduciendo. Toca la carátula para ver la letra (y el botón de letra para volver).
struct NowPlayingView: View {
    @Environment(AppSettings.self) private var design
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router
    @State private var showAddToPlaylist = false
    @State private var showSleepTimer = false
    @AppStorage("showLyrics") private var showLyrics = false
    @State private var showBigArtwork = false
    @State private var showSpeed = false
    @Environment(\.skin) private var skin

    var body: some View {
        if let song = player.current {
            playerBody(song)
                .fullScreenCover(isPresented: $showBigArtwork) {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        ArtworkView(song: song, size: nil, cornerRadius: 0)
                            .aspectRatio(1, contentMode: .fit)
                    }
                    .onTapGesture { showBigArtwork = false }
                }
                .sheet(isPresented: $showSpeed) { SpeedPitchSheet() }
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

    /// Lo que elijas en Personalización › Al tocar la carátula
    private func artworkTapped() {
        switch design.prefs.artworkTap {
        case .nothing: break
        case .lyrics: toggleLyrics()
        case .artwork: showBigArtwork = true
        case .playPause: player.togglePlayPause()
        }
    }

    private func toggleLyrics() {
        withAnimation(.spring(duration: 0.4)) { showLyrics.toggle() }
    }

    @ViewBuilder
    private func playerBody(_ song: Song) -> some View {
        let tint = design.prefs.tintedPlayer ? ArtworkColors.shared.color(for: song) : Color(white: 0.16)
        let isFavorite = library.isFavorite(song)

        Group {
            switch skin {
            case .spotify: spotifyLayout(song, isFavorite: isFavorite)
            case .musicolet: musicoletLayout(song, isFavorite: isFavorite)
            case .vinyl: vinylLayout(song, isFavorite: isFavorite)
            default: classicLayout(song, isFavorite: isFavorite)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .background {
            NowPlayingBackdrop(song: song, skin: skin)
                .ignoresSafeArea()
            // La carátula difuminada es más ancha que la pantalla: sin recortar tapaba la Cola al deslizar
            .clipped()
            .animation(.easeInOut(duration: 0.6), value: song.id)
        }
        .environment(\.colorScheme, .dark)
        .tint(.white)
        .topAreaColor(tint.blended(0.85, over: .black), key: song.id + (design.prefs.tintedPlayer ? "+" : "-"))
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistSheet(songIDs: [song.id])
                .tint(Color.brand)
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheet()
                .tint(Color.brand)
        }
    }

    @ViewBuilder
    private func classicLayout(_ song: Song, isFavorite: Bool) -> some View {
        VStack(spacing: 0) {
            // De dónde viene la música (en el tipo Apple Music, solo la rayita de arriba)
            if skin == .appleMusic {
                Capsule().fill(.white.opacity(0.35)).frame(width: 38, height: 5)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
            } else {
            VStack(spacing: 1) {
                Text("REPRODUCIENDO DESDE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(player.activeQueueName)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.top, 10)
            .onTapGesture { router.openQueue() }
            }

            // Carátula o letra
            Group {
                if showLyrics {
                    LyricsPanel(song: song, onTapBackground: toggleLyrics)
                        .padding(.top, 12)
                        .transition(.opacity)
                } else {
                    GeometryReader { geo in
                        let side = min(geo.size.width, geo.size.height)
                        ArtworkView(song: song, size: side, cornerRadius: 16)
                            .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
                            .scaleEffect(player.isPlaying ? 1 : 0.86)
                            .animation(.spring(duration: 0.5, bounce: 0.3), value: player.isPlaying)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .onTapGesture { artworkTapped() }
                    }
                    .padding(.vertical, 22)
                    .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)

            // Título y favorita
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    MarqueeText(text: song.title, font: .title2.bold())
                    MarqueeText(text: song.artist, font: .title3)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
                Button { library.toggleFavorite(song) } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.title2)
                        .foregroundStyle(isFavorite ? Color.brand : Color.white.opacity(0.85))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: isFavorite)
            }

            // Barra de tiempo
            ScrubBar(time: player.currentTime, total: player.duration) { player.seek(to: $0) }
                .blocksTabSwipe()
                .padding(.top, 18)

            // Controles principales
            HStack {
                Spacer()
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 30))
                        .frame(width: 64, height: 64)
                }
                Spacer()
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 48))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 80, height: 80)
                }
                Spacer()
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 30))
                        .frame(width: 64, height: 64)
                }
                Spacer()
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 6)

            if skin == .appleMusic {
                // Volumen del sistema, como en Apple Music
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").font(.caption)
                    SystemVolumeSlider().frame(height: 34)
                    Image(systemName: "speaker.wave.3.fill").font(.caption)
                }
                .foregroundStyle(.white.opacity(0.7))
                .blocksTabSwipe()
                .padding(.top, 4)
                HStack {
                    actionButton(player.isShuffled ? "shuffle.circle.fill" : "shuffle", active: player.isShuffled) { player.toggleShuffle() }
                    Spacer()
                    actionButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) { toggleLyrics() }
                    Spacer()
                    RoutePicker().frame(width: 34, height: 34)
                    Spacer()
                    actionButton("list.bullet", active: false) { router.openQueue() }
                    Spacer()
                    actionButton(player.repeatMode == .one ? "repeat.1.circle.fill"
                                 : player.repeatMode == .all ? "repeat.circle.fill" : "repeat",
                                 active: player.repeatMode != .off) { player.cycleRepeat() }
                }
                .padding(.top, 6)
                .padding(.bottom, 8)
            } else {
            // Acciones secundarias (el temporizador y lo demás, dentro de ⋯)
            HStack {
                actionButton(player.isShuffled ? "shuffle.circle.fill" : "shuffle", active: player.isShuffled) {
                    player.toggleShuffle()
                }
                Spacer()
                actionButton(player.repeatMode == .one ? "repeat.1.circle.fill"
                             : player.repeatMode == .all ? "repeat.circle.fill" : "repeat",
                             active: player.repeatMode != .off) {
                    player.cycleRepeat()
                }
                Spacer()
                actionButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) {
                    toggleLyrics()
                }
                Spacer()
                RoutePicker().frame(width: 34, height: 34)
                Spacer()
                moreMenu(song)
            }
            .padding(.top, 14)
            .padding(.bottom, 8)
            }
        }
    }

    private func moreMenu(_ song: Song) -> some View {
        Menu {
                    Button { showAddToPlaylist = true } label: {
                        Label("Añadir o quitar de playlist", systemImage: "text.badge.plus")
                    }
                    Button { if PlusStore.shared.require() { showSpeed = true } } label: {
                        Label("Velocidad y tono", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    Button { router.editTags([song]) } label: {
                        Label("Editar etiquetas", systemImage: "pencil")
                    }
                    Divider()
                    Button { showSleepTimer = true } label: {
                        Label(player.sleepTimerActive ? "Temporizador (activo)" : "Temporizador",
                              systemImage: player.sleepTimerActive ? "moon.zzz.fill" : "moon.zzz")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .frame(width: 34, height: 34)
                        .overlay(alignment: .topTrailing) {
                            if player.sleepTimerActive {
                                Circle().fill(Color.brand).frame(width: 7, height: 7)
                            }
                        }
                }
    }

    // MARK: - Piezas comunes de los diseños

    /// La letra, si está abierta; si no, lo que pase el diseño
    @ViewBuilder
    private func artOrLyrics<Art: View>(_ song: Song, @ViewBuilder art: () -> Art) -> some View {
        Group {
            if showLyrics {
                LyricsPanel(song: song, onTapBackground: toggleLyrics)
                    .padding(.top, 12)
                    .transition(.opacity)
            } else {
                art().transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var scrub: some View {
        ScrubBar(time: player.currentTime, total: player.duration) { player.seek(to: $0) }
            .blocksTabSwipe()
    }

    private func favoriteButton(_ song: Song, isFavorite: Bool, on: String = "heart.fill", off: String = "heart",
                                onColor: Color = .brand) -> some View {
        Button { library.toggleFavorite(song) } label: {
            Image(systemName: isFavorite ? on : off)
                .font(.title2)
                .foregroundStyle(isFavorite ? onColor : Color.white.opacity(0.85))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: isFavorite)
    }

    private func transport(prev: CGFloat, play: some View) -> some View {
        HStack {
            Button { player.previous() } label: {
                Image(systemName: "backward.end.fill").font(.system(size: prev)).frame(width: 56, height: 56)
            }
            Spacer()
            Button { player.togglePlayPause() } label: { play }
            Spacer()
            Button { player.next() } label: {
                Image(systemName: "forward.end.fill").font(.system(size: prev)).frame(width: 56, height: 56)
            }
        }
        .buttonStyle(PressableStyle())
    }

    private var playIcon: String { player.isPlaying ? "pause.fill" : "play.fill" }

    // MARK: - Tipo Spotify

    private func spotifyLayout(_ song: Song, isFavorite: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { if isSheet { router.playerSheet = false } else { router.openQueue() } } label: {
                    Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                Spacer()
                VStack(spacing: 1) {
                    Text("REPRODUCIENDO DESDE").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    Text(player.activeQueueName).font(.footnote.weight(.bold)).lineLimit(1)
                }
                Spacer()
                moreMenu(song)
            }
            .padding(.top, 6)

            artOrLyrics(song) {
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    ArtworkView(song: song, size: side, cornerRadius: 8)
                        .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .onTapGesture { artworkTapped() }
                }
                .padding(.vertical, 30)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    MarqueeText(text: song.title, font: .title2.weight(.heavy))
                    MarqueeText(text: song.artist, font: .body)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
                favoriteButton(song, isFavorite: isFavorite, on: "checkmark.circle.fill", off: "plus.circle", onColor: .green)
            }

            scrub.padding(.top, 14)

            HStack {
                actionButton("shuffle", active: player.isShuffled) { player.toggleShuffle() }
                    .foregroundStyle(player.isShuffled ? Color.green : .white)
                Spacer()
                transport(prev: 30, play:
                    Image(systemName: playIcon)
                        .font(.system(size: 28, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.black)
                        .frame(width: 68, height: 68)
                        .background(Circle().fill(.white))
                )
                .frame(maxWidth: 250)
                Spacer()
                actionButton(player.repeatMode == .one ? "repeat.1" : "repeat", active: player.repeatMode != .off) {
                    player.cycleRepeat()
                }
            }
            .padding(.top, 4)

            HStack {
                RoutePicker().frame(width: 34, height: 34)
                Spacer()
                actionButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) { toggleLyrics() }
                actionButton("list.bullet", active: false) { router.openQueue() }
            }
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
    }

    // MARK: - Tipo Musicolet

    private func musicoletLayout(_ song: Song, isFavorite: Bool) -> some View {
        let accent = design.accent.color
        let upNext: Song? = player.queue.indices.contains(player.index + 1) ? player.queue[player.index + 1] : nil
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "list.number").foregroundStyle(accent)
                Text(player.activeQueueName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(verbatim: "\(player.index + 1)/\(player.queue.count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                Spacer()
                moreMenu(song)
            }
            .padding(.top, 8)
            .onTapGesture { router.openQueue() }

            artOrLyrics(song) {
                GeometryReader { geo in
                    let side = min(geo.size.width * 0.86, geo.size.height)
                    ArtworkView(song: song, size: side, cornerRadius: 4)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .onTapGesture { artworkTapped() }
                }
                .padding(.vertical, 18)
            }

            VStack(spacing: 4) {
                MarqueeText(text: song.title, font: .title3.weight(.bold))
                Text(verbatim: "\(song.artist) — \(song.album)")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            scrub.padding(.top, 12)

            HStack {
                actionButton(player.isShuffled ? "shuffle.circle.fill" : "shuffle", active: player.isShuffled) { player.toggleShuffle() }
                Spacer()
                actionButton(player.repeatMode == .one ? "repeat.1.circle.fill"
                             : player.repeatMode == .all ? "repeat.circle.fill" : "repeat",
                             active: player.repeatMode != .off) { player.cycleRepeat() }
                Spacer()
                actionButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) { toggleLyrics() }
                Spacer()
                favoriteButton(song, isFavorite: isFavorite)
                Spacer()
                RoutePicker().frame(width: 34, height: 34)
            }

            transport(prev: 26, play:
                Image(systemName: playIcon)
                    .font(.system(size: 30, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(accent))
                    .shadow(color: accent.opacity(0.5), radius: 10)
            )
            .padding(.horizontal, 24)
            .padding(.top, 4)

            // Lo que suena después, como en Musicolet
            HStack(spacing: 8) {
                Text("SIGUIENTE").font(.caption2.weight(.bold)).foregroundStyle(accent)
                Text(verbatim: upNext.map { "\($0.title) · \($0.artist)" } ?? "—")
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
            .padding(.top, 8)
            .padding(.bottom, 6)
            .onTapGesture { router.openQueue() }
        }
    }

    // MARK: - Vinilo

    private func vinylLayout(_ song: Song, isFavorite: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                actionButton("list.bullet", active: false) { router.openQueue() }
                Spacer()
                Text(player.activeQueueName).font(.footnote.weight(.bold)).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(0.12)))
                Spacer()
                moreMenu(song)
            }
            .padding(.top, 6)

            artOrLyrics(song) {
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    SpinningDisc(song: song, size: side, spinning: player.isPlaying)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .onTapGesture { artworkTapped() }
                }
                .padding(.vertical, 26)
            }

            VStack(spacing: 4) {
                MarqueeText(text: song.title, font: .system(.title, design: .rounded).weight(.heavy))
                Text(song.artist).font(.system(.title3, design: .rounded)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            scrub.padding(.top, 16)

            HStack {
                actionButton(player.isShuffled ? "shuffle.circle.fill" : "shuffle", active: player.isShuffled) { player.toggleShuffle() }
                Spacer()
                transport(prev: 28, play:
                    Image(systemName: playIcon)
                        .font(.system(size: 34, weight: .bold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 84, height: 84)
                        .background(Circle().fill(.white.opacity(0.16)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
                )
                .frame(maxWidth: 260)
                Spacer()
                favoriteButton(song, isFavorite: isFavorite)
            }
            .padding(.top, 6)

            HStack(spacing: 28) {
                actionButton(player.repeatMode == .one ? "repeat.1.circle.fill"
                             : player.repeatMode == .all ? "repeat.circle.fill" : "repeat",
                             active: player.repeatMode != .off) { player.cycleRepeat() }
                actionButton(showLyrics ? "quote.bubble.fill" : "quote.bubble", active: showLyrics) { toggleLyrics() }
                RoutePicker().frame(width: 34, height: 34)
            }
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
    }

    private func actionButton(_ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(active ? Color.white : Color.white.opacity(0.6))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.plain)
    }
}

/// Barra de tiempo que se ensancha al arrastrarla (como en Apple Music)
struct ScrubBar: View {
    let time: Double
    let total: Double
    let onSeek: (Double) -> Void
    @Environment(Router.self) private var router
    @State private var dragging = false
    @State private var dragValue: Double = 0
    /// Al tocarlo: tiempo que queda ↔ duración total
    @AppStorage("timeShowsTotal") private var showsTotal = false
    /// Ajuste: el tiempo que queda (o la duración) a la izquierda
    @AppStorage("timeRightOnLeft") private var swapSides = false

    private var safeTotal: Double { max(total, 1) }
    private var shown: Double { dragging ? dragValue : min(time, safeTotal) }

    /// Lo que queda o la duración total; tócalo para cambiar
    private var endLabel: some View {
        Text(verbatim: showsTotal ? safeTotal.mmss : "-" + max(0, safeTotal - shown).mmss)
            .contentTransition(.numericText())
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { showsTotal.toggle() } }
    }

    var body: some View {
        let fraction = CGFloat(shown / safeTotal)

        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white).frame(width: max(0, geo.size.width * fraction))
                }
                .frame(height: dragging ? 10 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            router.isDraggingControl = true
                            if !dragging { dragging = true }
                            let x = min(max(0, value.location.x), geo.size.width)
                            dragValue = Double(x / max(geo.size.width, 1)) * safeTotal
                        }
                        .onEnded { _ in
                            onSeek(dragValue)
                            dragging = false
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(300))
                                router.isDraggingControl = false
                            }
                        }
                )
            }
            .frame(height: 22)
            .animation(.spring(duration: 0.25), value: dragging)

            HStack {
                if swapSides { endLabel } else { Text(shown.mmss) }
                Spacer()
                if swapSides { Text(shown.mmss) } else { endLabel }
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(Color.white.opacity(dragging ? 0.95 : 0.6))
        }
    }
}

/// Botón que se encoge un poco al pulsarlo
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// Velocidad y tono de la reproducción
struct SpeedPitchSheet: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Velocidad")
                        Spacer()
                        Text(String(format: "%.2f×", player.playbackRate)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { Double(player.playbackRate) },
                                          set: { player.setSpeed(rate: Float(($0 * 20).rounded() / 20)) }),
                           in: 0.5...2, onEditingChanged: { router.isDraggingControl = $0 })
                    HStack {
                        ForEach([0.75, 1.0, 1.25, 1.5], id: \.self) { v in
                            Button(String(format: "%g×", v)) { player.setSpeed(rate: Float(v)) }
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                Section {
                    HStack {
                        Text("Tono")
                        Spacer()
                        Text(verbatim: player.pitchSemitones == 0 ? loc("Original")
                             : String(format: "%+.0f", player.pitchSemitones) + " " + loc("semitonos"))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Stepper(value: Binding(get: { Double(player.pitchSemitones) },
                                           set: { player.setSpeed(pitch: Float($0)) }),
                            in: -12...12, step: 1) {
                        Text("Subir o bajar el tono")
                    }
                } footer: {
                    Text("Cambiar la velocidad no cambia el tono, y al revés. Útil para practicar o sacar una canción de oído.")
                }
                Section {
                    Button("Volver a lo normal") { player.setSpeed(rate: 1, pitch: 0) }
                        .disabled(player.playbackRate == 1 && player.pitchSemitones == 0)
                }
            }
            .navigationTitle("Velocidad y tono")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}


/// Fondo de Sonando (color de la carátula + carátula difuminada). Lo usa también
/// la raíz de la app para pintar la zona de la hora y la cámara sin franja.
struct NowPlayingBackdrop: View {
    let song: Song
    var skin: Skin = .original
    @Environment(AppSettings.self) private var design

    var body: some View {
        let tint = design.prefs.tintedPlayer ? ArtworkColors.shared.color(for: song) : Color(white: 0.16)
        switch skin {
        case .spotify:
            // Degradado del color de la carátula a negro, sin difuminar
            LinearGradient(colors: [tint.blended(0.9, over: .black), tint.blended(0.45, over: .black), Color(white: 0.07)],
                           startPoint: .top, endPoint: .bottom)
        case .musicolet:
            // Liso y oscuro
            tint.blended(0.3, over: UIColor(white: 0.08, alpha: 1))
        default:
            classic(tint)
        }
    }

    @ViewBuilder
    private func classic(_ tint: Color) -> some View {
        ZStack {
            LinearGradient(colors: [tint, tint.opacity(0.75), .black],
                           startPoint: .top, endPoint: .bottom)
            if design.prefs.tintedPlayer, let image = ArtworkCache.shared.image(for: song) {
                Color.clear.overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 80)
                        .opacity(0.35)
                }
            }
            Color.black.opacity(0.15)
        }
    }
}


/// Barra de volumen del iPhone (la de verdad, la que mueven los botones laterales)
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.showsVolumeSlider = true
        v.tintColor = .white
        v.setRouteButtonImage(nil, for: .normal)
        if let slider = v.subviews.compactMap({ $0 as? UISlider }).first {
            slider.minimumTrackTintColor = .white
            slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.25)
        }
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
