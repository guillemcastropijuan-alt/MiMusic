import SwiftUI
import AVKit

/// Carátula cuadrada (o degradado con nota si no tiene)
struct ArtworkView: View {
    let song: Song?
    var size: CGFloat? = nil
    var cornerRadius: CGFloat = 8

    var body: some View {
        Color.clear
            .frame(width: size, height: size)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let song, let image = ArtworkCache.shared.image(for: song) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    GeometryReader { geo in
                        ZStack {
                            LinearGradient(colors: [.pink, .purple],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "music.note")
                                .font(.system(size: geo.size.width * 0.4, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}

struct SongRow: View {
    let song: Song
    var showArtwork = true
    @Environment(PlayerManager.self) private var player
    @Environment(\.skin) private var skin

    var body: some View {
        let isCurrent = player.current?.id == song.id
        let corner = skin.rowCorner
        HStack(spacing: 12) {
            if showArtwork {
                ArtworkView(song: song, size: skin.rowArtwork, cornerRadius: corner)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: corner, style: .continuous)
                                .fill(.black.opacity(0.45))
                            PlayingIndicator(isPlaying: player.isPlaying)
                                .foregroundStyle(.white)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: skin == .musicolet ? 1 : 3) {
                Text(song.title)
                    .font((skin == .musicolet ? Font.subheadline : .body).weight(isCurrent ? .semibold : skin.rowTitleWeight))
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(verbatim: skin.rowShowsAlbum ? "\(song.artist) · \(song.album)" : song.artist)
                    .font(skin == .musicolet ? .caption : .subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isCurrent && !showArtwork {
                PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(.tint)
            } else {
                switch skin.rowTrailing {
                case .duration:
                    Text(song.duration.mmss)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                case .more:
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                case .none:
                    EmptyView()
                }
            }
        }
        .padding(.vertical, skin == .musicolet ? 0 : 2)
        .contentShape(Rectangle())
    }
}

/// Ondas animadas de "sonando ahora"
struct PlayingIndicator: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: 16, weight: .bold))
            .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: isPlaying)
    }
}

/// Botones al estilo Apple Music (Reproducir / Aleatorio)
struct PillButtonStyle: ButtonStyle {
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .padding(.vertical, 13)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .foregroundStyle(filled ? Color.white : Color.brand)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(filled ? Color.brand : Color(uiColor: .secondarySystemFill))
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Texto completo si cabe; si no, solo el icono (nunca "Repro-ducir")
private struct FittingLabel: View {
    let title: String
    let icon: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Label(loc(title), systemImage: icon).fixedSize()
            Image(systemName: icon)
        }
    }
}

struct PlayShuffleButtons: View {
    let songs: [Song]
    /// Nombre que tomará la cola (álbum, artista, lista…)
    var name: String = "Cola"
    @Environment(PlayerManager.self) private var player
    @Environment(\.skin) private var skin

    var body: some View {
        Group {
            switch skin {
            case .spotify: spotify
            case .musicolet: musicolet
            case .vinyl: vinyl
            default: classic
            }
        }
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.5 : 1)
    }

    private var newQueueMenu: some View {
        Menu {
            Button { if PlusStore.shared.require() { player.playInNewQueue(songs, from: name) } } label: {
                Label("Reproducir en una cola nueva", systemImage: "plus.square.on.square")
            }
            Button { if PlusStore.shared.require() { player.playInNewQueue(songs, from: name, shuffle: true) } } label: {
                Label("Aleatorio en una cola nueva", systemImage: "shuffle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 44)
        }
    }

    // Spotify: ⋯ a la izquierda; aleatorio y el gran botón verde a la derecha
    private var spotify: some View {
        HStack(spacing: 14) {
            newQueueMenu
            Spacer()
            Button { player.shufflePlay(songs, from: name) } label: {
                Image(systemName: "shuffle").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            Button { player.playInOrder(songs, from: name) } label: {
                Image(systemName: "play.fill").font(.title2).foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.green))
            }
            .buttonStyle(PressableStyle())
        }
        .buttonStyle(.plain)
    }

    // Musicolet: dos botones planos del color elegido
    private var musicolet: some View {
        HStack(spacing: 8) {
            Button { player.playInOrder(songs, from: name) } label: {
                Label("Reproducir", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.tint))
            }
            Button { player.shufflePlay(songs, from: name) } label: {
                Label("Aleatorio", systemImage: "shuffle").frame(maxWidth: .infinity).padding(.vertical, 10)
                    .foregroundStyle(.tint)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.tint, lineWidth: 1.5))
            }
            newQueueMenu
        }
        .font(.subheadline.weight(.bold))
        .buttonStyle(.plain)
    }

    // Vinilo: botones redondos
    private var vinyl: some View {
        HStack(spacing: 22) {
            Button { player.shufflePlay(songs, from: name) } label: {
                Image(systemName: "shuffle").font(.title3.weight(.bold))
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(Color.primary.opacity(0.1)))
            }
            Button { player.playInOrder(songs, from: name) } label: {
                Image(systemName: "play.fill").font(.title.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 74, height: 74)
                    .background(Circle().fill(.tint))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            }
            .buttonStyle(PressableStyle())
            newQueueMenu
                .frame(width: 54, height: 54)
                .background(Circle().fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    private var classic: some View {
        HStack(spacing: 10) {
            Button { player.playInOrder(songs, from: name) } label: {
                FittingLabel(title: "Reproducir", icon: "play.fill")
            }
            .buttonStyle(PillButtonStyle(filled: false))
            Button { player.shufflePlay(songs, from: name) } label: {
                FittingLabel(title: "Aleatorio", icon: "shuffle")
            }
            .buttonStyle(PillButtonStyle(filled: false))
            Menu {
                Button { if PlusStore.shared.require() { player.playInNewQueue(songs, from: name) } } label: {
                    Label("Reproducir en una cola nueva", systemImage: "plus.square.on.square")
                }
                Button { if PlusStore.shared.require() { player.playInNewQueue(songs, from: name, shuffle: true) } } label: {
                    Label("Aleatorio en una cola nueva", systemImage: "shuffle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .foregroundStyle(Color.brand)
                    .frame(width: 46, height: 47)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemFill)))
            }
        }
    }
}

/// Foto de una playlist: la que elijas o, si no, un mosaico con sus carátulas
struct PlaylistCoverView: View {
    let playlist: Playlist
    let size: CGFloat
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let radius = max(6, size * 0.08)
        Group {
            if let image = library.playlistCover(for: playlist.id) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                let covers = Array(library.songs(in: playlist).filter(\.hasArtwork)
                    .reduce(into: [Song]()) { acc, song in
                        if !acc.contains(where: { $0.album == song.album }) { acc.append(song) }
                    }
                    .prefix(4))
                if covers.count >= 4 {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ArtworkView(song: covers[0], size: size / 2, cornerRadius: 0)
                            ArtworkView(song: covers[1], size: size / 2, cornerRadius: 0)
                        }
                        HStack(spacing: 0) {
                            ArtworkView(song: covers[2], size: size / 2, cornerRadius: 0)
                            ArtworkView(song: covers[3], size: size / 2, cornerRadius: 0)
                        }
                    }
                } else {
                    ArtworkView(song: covers.first, size: size, cornerRadius: 0)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Icono en un cuadrado de color (como en Ajustes del iPhone)
struct IconTile: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(color.gradient))
    }
}

/// Fondo con la carátula difuminada (cabeceras de álbum y artista)
struct ArtworkBackdrop: View {
    let song: Song?
    /// Arriba del todo, color liso (para que empalme con la franja de la cámara)
    var flatTop = false

    var body: some View {
        // El color manda en el tamaño; la imagen difuminada va encima sin agrandarlo
        ArtworkColors.shared.color(for: song)
            .overlay {
                if let song, let image = ArtworkCache.shared.image(for: song) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 50)
                        .opacity(0.8)
                }
            }
            .overlay {
                if flatTop {
                    LinearGradient(colors: [ArtworkColors.shared.color(for: song), .clear],
                                   startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3))
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, Color(uiColor: .systemBackground)],
                               startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
            }
            .clipped()
    }
}

/// Opciones del menú contextual (mantener pulsada una canción)
struct SongMenuItems: View {
    let song: Song
    var onAddToPlaylist: () -> Void
    var onDelete: (() -> Void)? = nil
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.songInfo = song } label: {
            Label("Información de canción", systemImage: "info.circle")
        }
        Button { library.toggleFavorite(song) } label: {
            if library.isFavorite(song) {
                Label("Quitar de favoritas", systemImage: "heart.slash")
            } else {
                Label("Añadir a favoritas", systemImage: "heart")
            }
        }
        Button { player.playNext(song) } label: {
            Label("Reproducir a continuación", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { player.addToQueue(song) } label: {
            Label("Añadir a la cola", systemImage: "text.line.last.and.arrowtriangle.forward")
        }
        Button(action: onAddToPlaylist) {
            Label("Añadir o quitar de playlist", systemImage: "text.badge.plus")
        }
        Button { router.editTags([song]) } label: {
            Label("Editar etiquetas", systemImage: "pencil")
        }
        Button { router.changeArtwork([song]) } label: {
            Label("Cambiar carátula", systemImage: "photo")
        }
        Button { library.setExcluded([song.id], true) } label: {
            Label("Ocultar de la biblioteca", systemImage: "eye.slash")
        }
        if let onDelete {
            Button(role: .destructive, action: onDelete) {
                Label("Borrar del iPhone", systemImage: "trash")
            }
        }
    }
}

/// Botón de AirPlay / Bluetooth
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Añadir o quitar de playlists: cada lista dice si la canción ya está (✓) y se cambia con un toque
struct AddToPlaylistSheet: View {
    let songIDs: [String]
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var newName = ""

    /// Cuántas de las canciones están ya en la lista
    private func contained(in playlist: Playlist) -> Int {
        songIDs.filter { playlist.songIDs.contains($0) }.count
    }

    private var inLists: [Playlist] {
        library.playlists.filter { contained(in: $0) == songIDs.count && !songIDs.isEmpty }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showNew = true } label: {
                        Label("Nueva playlist", systemImage: "plus")
                    }
                } footer: {
                    if inLists.isEmpty {
                        Text("No está en ninguna playlist.")
                    } else {
                        Text(verbatim: loc("Está en: %@", inLists.map(\.name).joined(separator: ", ")))
                    }
                }
                Section {
                    ForEach(library.playlists) { playlist in
                        let n = contained(in: playlist)
                        let all = n == songIDs.count && n > 0
                        Button {
                            if all {
                                library.remove(songIDs, from: playlist.id)
                            } else {
                                library.add(songIDs, to: playlist.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: all ? "checkmark.circle.fill" : (n > 0 ? "minus.circle" : "circle"))
                                    .font(.title3)
                                    .foregroundStyle(all ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                                Text(playlist.name).foregroundStyle(.primary)
                                Spacer()
                                Text(all ? "Quitar" : "Añadir")
                                    .font(.subheadline)
                                    .foregroundStyle(all ? .red : .accentColor)
                            }
                        }
                    }
                } footer: {
                    Text("Toca una lista para añadir o quitar. ✓ = ya está ahí.")
                }
            }
            .navigationTitle("Playlists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
            .sheet(isPresented: $showNew) {
                NewPlaylistSheet { name in
                    let playlist = library.createPlaylist(named: name)
                    library.add(songIDs, to: playlist.id)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Foto del artista; mientras no hay, la carátula de una de sus canciones
struct ArtistPhotoView: View {
    let name: String
    let fallback: Song?
    var size: CGFloat? = nil
    @State private var photos = ArtistPhotoStore.shared

    var body: some View {
        Group {
            if let image = photos.image(for: name) {
                Color.clear
                    .frame(width: size, height: size)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(Circle())
                    .overlay { Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
            } else {
                ArtworkView(song: fallback, size: size, cornerRadius: (size ?? 100) / 2)
                    .clipShape(Circle())
            }
        }
        .task(id: name) { photos.request(name) }
    }
}

/// Botón «⋯» a la derecha de cada canción (mismas opciones que al mantener pulsado)
struct SongMenuModifier: ViewModifier {
    let song: Song
    var onAddToPlaylist: () -> Void
    var onDelete: (() -> Void)? = nil

    func body(content: Content) -> some View {
        content
            .padding(.trailing, 34)
            .overlay(alignment: .trailing) {
                Menu {
                    SongMenuItems(song: song, onAddToPlaylist: onAddToPlaylist, onDelete: onDelete)
                } label: {
                    MoreGlyph()
                }
                .buttonStyle(.borderless)
            }
            .contextMenu {
                SongMenuItems(song: song, onAddToPlaylist: onAddToPlaylist, onDelete: onDelete)
            }
    }
}

extension View {
    func songMenu(song: Song, onAddToPlaylist: @escaping () -> Void, onDelete: (() -> Void)? = nil) -> some View {
        modifier(SongMenuModifier(song: song, onAddToPlaylist: onAddToPlaylist, onDelete: onDelete))
    }
}

/// El «⋯» de las filas
struct MoreGlyph: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 34, height: 44)
            .contentShape(Rectangle())
    }
}

/// Información de canción: etiquetas, archivo y escuchas
struct SongInfoSheet: View {
    let song: Song
    @Environment(StatsStore.self) private var stats
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ArtworkView(song: song, size: 72, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.title).font(.headline).lineLimit(2)
                            Text(song.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Etiquetas") {
                    info("Título", song.title)
                    info("Artista", song.artist)
                    if let aa = song.albumArtist { info("Artista del álbum", aa) }
                    info("Álbum", song.album)
                    if let d = song.discNumber { info("Disco", "\(d)") }
                    if let t = song.trackNumber { info("Pista", "\(t)") }
                    info("Año", song.year.map { "\($0)" } ?? "—")
                    info("Género", song.genre ?? "—")
                    info("Duración", song.duration.mmss)
                }
                Section("Archivo") {
                    info("Formato", song.url.pathExtension.uppercased())
                    info("Tamaño", ByteCountFormatter.string(fromByteCount: song.fileSize, countStyle: .file))
                    if song.duration > 0 {
                        info("Calidad aprox.", "\(Int(Double(song.fileSize) * 8 / song.duration / 1000)) kbps")
                    }
                    if let added = song.addedAt {
                        info("Añadida", Date(timeIntervalSince1970: added).formatted(date: .abbreviated, time: .omitted))
                    }
                    info("Ruta", song.id)
                }
                Section("Escuchas") {
                    info("Veces escuchada", "\(stats.playCount(for: song.id))")
                }
                Section {
                    Button {
                        dismiss()
                        router.editTags([song])
                    } label: {
                        Label("Editar etiquetas", systemImage: "pencil")
                    }
                }
            }
            .navigationTitle("Información")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func info(_ label: String, _ value: String) -> some View {
        LabeledContent(label) {
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}


// MARK: - Pantallas con cabecera de color (álbum, artista)

/// Fondo de la cabecera: se adapta a lo alta que sea (nunca corta el texto)
/// y su borde de arriba es liso, del mismo color que lo que hay encima
struct HeaderBackdrop: View {
    let song: Song?

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemBackground)
            ArtworkBackdrop(song: song)
                .opacity(0.7)
        }
    }
}

/// Pantalla con cabecera de color. La barra de arriba (la franja oscura con «atrás» y los
/// botones) se queda fija y siempre visible. Detrás, el fondo difuminado de la carátula:
/// al bajar sube con la cabecera; al tirar hacia abajo estando arriba se queda quieto
/// (se ve más fondo, sin estirarse). Abajo del todo, solo el negro de las canciones.
struct ColorHeaderScroll<Header: View, Content: View>: View {
    let song: Song?
    let key: String
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content
    /// Cuánto has bajado (0 arriba del todo; negativo al tirar hacia abajo)
    @State private var scrolled: CGFloat = 0
    @State private var headerHeight: CGFloat = 420

    var body: some View {
        let top = ArtworkColors.shared.color(for: song).blended(0.7)
        ScrollView {
            VStack(spacing: 0) {
                header
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    .background(ScrollOffsetReader { value in
                        // Más allá de la cabecera no hace falta seguir (así no se redibuja de más)
                        let v = min(value, headerHeight + 300)
                        if v != scrolled { scrolled = v }
                    })
                    .reportsScrollTop()
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    content
                }
                .background(Color(uiColor: .systemBackground))
            }
        }
        .background(alignment: .top) {
            GeometryReader { g in
                // La barra mide lo que hay desde arriba de la pantalla hasta donde empieza el contenido
                let barHeight = max(g.frame(in: .global).minY, g.safeAreaInsets.top)
                // El fondo va pegado a la info (se mueve con ella, también al tirar hacia abajo).
                // Tiene un trozo de más por arriba, fuera de la pantalla: al tirar se ve ese trozo,
                // así no queda hueco ni se estira la imagen.
                let extra: CGFloat = 500
                VStack(spacing: 0) {
                    HeaderBackdrop(song: song)
                        .frame(height: headerHeight + barHeight + 40 + extra)
                        .offset(y: -extra - max(scrolled, -extra))
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
            }
        }
        .background(Color(uiColor: .systemBackground))
        // Franja oscura fija detrás de «atrás» y los botones
        .overlay(alignment: .top) {
            GeometryReader { g in
                // La barra mide lo que hay desde arriba de la pantalla hasta donde empieza el contenido
                let barHeight = max(g.frame(in: .global).minY, g.safeAreaInsets.top)
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(Color.black.opacity(0.25))
                        .frame(height: barHeight)
                        .overlay(alignment: .bottom) { Divider() }
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
            }
            .allowsHitTesting(false)
        }
        .topAreaColor(top, key: key)
    }
}

/// Lee cuánto se ha desplazado la lista (del UIScrollView de verdad)
private struct ScrollOffsetReader: UIViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) { view.onChange = onChange }

    final class ReaderView: UIView {
        var onChange: ((CGFloat) -> Void)?
        private var observation: NSKeyValueObservation?
        private var last: CGFloat = .nan

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard window != nil else { return }
            var v = superview
            while let current = v, !(current is UIScrollView) { v = current.superview }
            guard let scroll = v as? UIScrollView else { return }
            observation = scroll.observe(\.contentOffset, options: [.initial, .new]) { [weak self] sv, _ in
                let value = (sv.contentOffset.y + sv.adjustedContentInset.top).rounded()
                DispatchQueue.main.async {
                    guard let self, value != self.last else { return }
                    self.last = value
                    self.onChange?(value)
                }
            }
        }
    }
}

/// Título de apartado dentro de esas pantallas (fijo arriba al bajar)
struct ScrollSectionHeader: View {
    let title: String
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon) }
            Text(verbatim: title)
        }
        .font(.headline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background(Color(uiColor: .systemBackground))
    }
}


// MARK: - Botones de arriba en blanco

extension View {
    /// Atrás y los botones de la barra en blanco (para pantallas con fondo de color)
    func whiteNavigationBarItems() -> some View {
        background(NavBarTintSetter())
    }
}

private struct NavBarTintSetter: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.navigationBar.tintColor = .white
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.navigationBar.tintColor = .white
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.navigationBar.tintColor = nil
        }
    }
}
