import SwiftUI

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
                    PlayShuffleButtons(songs: songs, name: playlist.name).listRowSeparator(.hidden)
                }
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(songs, startAt: index, from: playlist.name) } label: {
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
