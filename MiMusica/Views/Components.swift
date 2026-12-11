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

    var body: some View {
        let isCurrent = player.current?.id == song.id
        HStack(spacing: 12) {
            if showArtwork {
                ArtworkView(song: song, size: 48, cornerRadius: 8)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.black.opacity(0.45))
                            PlayingIndicator(isPlaying: player.isPlaying)
                                .foregroundStyle(.white)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text("\(song.artist) · \(song.album)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isCurrent && !showArtwork {
                PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(.tint)
            } else {
                Text(song.duration.mmss)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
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

/// Botones con forma de píldora (Reproducir / Aleatorio)
struct PillButtonStyle: ButtonStyle {
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .foregroundStyle(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background(
                Capsule().fill(filled ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.pink.opacity(0.15)))
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PlayShuffleButtons: View {
    let songs: [Song]
    /// Nombre que tomará la cola (álbum, artista, lista…)
    var name: String = "Cola"
    @Environment(PlayerManager.self) private var player

    var body: some View {
        HStack(spacing: 10) {
            Button { player.playInOrder(songs, from: name) } label: {
                Label("Reproducir", systemImage: "play.fill")
            }
            .buttonStyle(PillButtonStyle(filled: true))
            Button { player.shufflePlay(songs, from: name) } label: {
                Label("Aleatorio", systemImage: "shuffle")
            }
            .buttonStyle(PillButtonStyle(filled: false))
            Menu {
                Button { player.playInNewQueue(songs, from: name) } label: {
                    Label("Reproducir en una cola nueva", systemImage: "plus.square.on.square")
                }
                Button { player.playInNewQueue(songs, from: name, shuffle: true) } label: {
                    Label("Aleatorio en una cola nueva", systemImage: "shuffle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.pink.opacity(0.15)))
            }
        }
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.5 : 1)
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

    var body: some View {
        ZStack {
            ArtworkColors.shared.color(for: song)
            if let song, let image = ArtworkCache.shared.image(for: song) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 50)
                    .opacity(0.8)
            }
            LinearGradient(colors: [.clear, Color(uiColor: .systemBackground)],
                           startPoint: .center, endPoint: .bottom)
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
            Label("Añadir a playlist", systemImage: "text.badge.plus")
        }
        Button { router.editTags([song]) } label: {
            Label("Editar etiquetas", systemImage: "pencil")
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

/// Hoja para añadir canciones a una playlist existente o nueva
struct AddToPlaylistSheet: View {
    let songIDs: [String]
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Button { showNew = true } label: {
                    Label("Nueva playlist", systemImage: "plus")
                }
                ForEach(library.playlists) { playlist in
                    Button {
                        library.add(songIDs, to: playlist.id)
                        dismiss()
                    } label: {
                        HStack {
                            Text(playlist.name).foregroundStyle(.primary)
                            Spacer()
                            Text("\(playlist.songIDs.count)").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Añadir a playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
            .alert("Nueva playlist", isPresented: $showNew) {
                TextField("Nombre", text: $newName)
                Button("Crear") {
                    let playlist = library.createPlaylist(named: newName)
                    library.add(songIDs, to: playlist.id)
                    newName = ""
                    dismiss()
                }
                Button("Cancelar", role: .cancel) { newName = "" }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
