import SwiftUI

/// Barra pequeña del reproductor (abajo, en todas las pestañas menos Reproduciendo)
struct MiniPlayerView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        if let song = player.current {
            let tint = ArtworkColors.shared.color(for: song)
            let progress = player.duration > 0 ? min(1, player.currentTime / player.duration) : 0

            HStack(spacing: 12) {
                ArtworkView(song: song, size: 44, cornerRadius: 8)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(text: song.title, font: .subheadline.weight(.semibold))
                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 42, height: 42)
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 36, height: 42)
                }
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
            .contentShape(Rectangle())
            .onTapGesture { router.tab = .nowPlaying }
        }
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

        VStack(spacing: 0) {
            // De dónde viene la música
            VStack(spacing: 1) {
                Text("REPRODUCIENDO DESDE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(player.activeQueueName)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.top, 10)
            .onTapGesture { router.tab = .queue }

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
                Menu {
                    Button { showAddToPlaylist = true } label: {
                        Label("Añadir o quitar de playlist", systemImage: "text.badge.plus")
                    }
                    Button { showSpeed = true } label: {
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
            .padding(.top, 14)
            .padding(.bottom, 8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .background {
            NowPlayingBackdrop(song: song)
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
    @Environment(AppSettings.self) private var design

    var body: some View {
        let tint = design.prefs.tintedPlayer ? ArtworkColors.shared.color(for: song) : Color(white: 0.16)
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
