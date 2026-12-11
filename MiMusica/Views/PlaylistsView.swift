import SwiftUI

struct PlaylistsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        List {
            ForEach(library.playlists) { playlist in
                NavigationLink {
                    PlaylistDetailView(playlistID: playlist.id)
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(song: library.songs(in: playlist).first(where: \.hasArtwork),
                                    size: 56, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name).font(.headline)
                            Text("\(library.songs(in: playlist).count) canciones")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { library.deletePlaylists(at: $0) }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
            }
        }
        .alert("Nueva playlist", isPresented: $showNew) {
            TextField("Nombre", text: $newName)
            Button("Crear") { library.createPlaylist(named: newName); newName = "" }
            Button("Cancelar", role: .cancel) { newName = "" }
        }
        .overlay {
            if library.playlists.isEmpty {
                ContentUnavailableView {
                    Label("Sin playlists", systemImage: "music.note.list")
                } description: {
                    Text("Crea una y añade canciones desde aquí o manteniendo pulsada cualquier canción.")
                } actions: {
                    Button("Crear playlist") { showNew = true }.buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var showPicker = false
    @State private var showRename = false
    @State private var newName = ""
    @State private var editMode: EditMode = .inactive

    var body: some View {
        if let playlist = library.playlists.first(where: { $0.id == playlistID }) {
            let songs = library.songs(in: playlist)
            List {
                if !songs.isEmpty {
                    PlayShuffleButtons(songs: songs).listRowSeparator(.hidden)
                }
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(songs, startAt: index) } label: {
                        SongRow(song: song)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    var updated = songs
                    updated.remove(atOffsets: offsets)
                    library.setSongs(updated, for: playlistID)
                }
                .onMove { from, to in
                    var updated = songs
                    updated.move(fromOffsets: from, toOffset: to)
                    library.setSongs(updated, for: playlistID)
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, $editMode)
            .navigationTitle(playlist.name)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !songs.isEmpty {
                        Button(editMode.isEditing ? "Hecho" : "Ordenar") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                    }
                    Menu {
                        Button { showPicker = true } label: { Label("Añadir canciones", systemImage: "plus") }
                        Button { newName = playlist.name; showRename = true } label: {
                            Label("Cambiar nombre", systemImage: "pencil")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showPicker) { SongPickerSheet(playlistID: playlistID) }
            .alert("Cambiar nombre", isPresented: $showRename) {
                TextField("Nombre", text: $newName)
                Button("Guardar") { library.renamePlaylist(playlistID, to: newName) }
                Button("Cancelar", role: .cancel) {}
            }
            .overlay {
                if songs.isEmpty {
                    ContentUnavailableView {
                        Label("Playlist vacía", systemImage: "music.note.list")
                    } actions: {
                        Button("Añadir canciones") { showPicker = true }.buttonStyle(.borderedProminent)
                    }
                }
            }
        } else {
            ContentUnavailableView("Playlist borrada", systemImage: "music.note.list")
        }
    }
}

/// Selector múltiple de canciones para una playlist
struct SongPickerSheet: View {
    let playlistID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List(library.search(searchText)) { song in
                Button {
                    if selected.contains(song.id) { selected.remove(song.id) } else { selected.insert(song.id) }
                } label: {
                    HStack {
                        SongRow(song: song)
                        Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selected.contains(song.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Buscar")
            .navigationTitle("Añadir canciones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? "Añadir" : "Añadir (\(selected.count))") {
                        let ordered = library.songs.filter { selected.contains($0.id) }.map(\.id)
                        library.add(ordered, to: playlistID)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}
