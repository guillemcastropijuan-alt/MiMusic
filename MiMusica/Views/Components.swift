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
    }
}

struct SongRow: View {
    let song: Song
    @Environment(PlayerManager.self) private var player

    var body: some View {
        let isCurrent = player.current?.id == song.id
        HStack(spacing: 12) {
            ArtworkView(song: song, size: 48, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text("\(song.artist) · \(song.album)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isCurrent {
                Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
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
                Label("Reproducir", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            Button { player.shufflePlay(songs, from: name) } label: {
                Label("Aleatorio", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            Menu {
                Button { player.playInNewQueue(songs, from: name) } label: {
                    Label("Reproducir en una cola nueva", systemImage: "plus.square.on.square")
                }
                Button { player.playInNewQueue(songs, from: name, shuffle: true) } label: {
                    Label("Aleatorio en una cola nueva", systemImage: "shuffle")
                }
            } label: {
                Image(systemName: "ellipsis").frame(height: 20)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(songs.isEmpty)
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
