import SwiftUI
import UniformTypeIdentifiers

struct SongsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var searchText = ""
    @State private var showImporter = false
    @State private var songForPlaylist: Song?
    @State private var songToDelete: Song?

    var body: some View {
        let songs = library.search(searchText)

        List {
            if !songs.isEmpty && searchText.isEmpty {
                PlayShuffleButtons(songs: songs, name: "Todas las canciones")
                    .listRowSeparator(.hidden)
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button { player.play(songs, startAt: index, from: "Todas las canciones") } label: {
                    SongRow(song: song)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    SongMenuItems(song: song,
                                  onAddToPlaylist: { songForPlaylist = song },
                                  onDelete: { songToDelete = song })
                }
                .swipeActions(edge: .trailing) {
                    Button { songToDelete = song } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                    .tint(.red)
                    Button { songForPlaylist = song } label: {
                        Label("Playlist", systemImage: "text.badge.plus")
                    }
                    .tint(.indigo)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Todas las canciones")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Canciones, artistas o álbumes")
        .refreshable { await library.rescan() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: {
                    Image(systemName: "plus")
                }
            }
            if library.isScanning {
                ToolbarItem(placement: .topBarLeading) { ProgressView() }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .confirmationDialog("¿Borrar esta canción del iPhone?",
                            isPresented: Binding(get: { songToDelete != nil },
                                                 set: { if !$0 { songToDelete = nil } }),
                            titleVisibility: .visible,
                            presenting: songToDelete) { song in
            Button("Borrar «\(song.title)»", role: .destructive) { library.delete(song) }
        }
        .overlay {
            if library.songs.isEmpty {
                ContentUnavailableView {
                    Label("Aún no hay música", systemImage: "music.note")
                } description: {
                    Text("Importa canciones desde Archivos o pásalas desde el ordenador a la carpeta «Mi Música».")
                } actions: {
                    Button("Importar canciones") { showImporter = true }
                        .buttonStyle(.borderedProminent)
                }
            } else if songs.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}
