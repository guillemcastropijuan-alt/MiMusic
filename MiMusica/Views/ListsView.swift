import SwiftUI

/// Pestaña Listas: listas automáticas + tus playlists
struct ListsView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @State private var showNew = false
    @State private var newName = ""
    @State private var newSmartList: SmartList?
    @State private var searchText = ""
    @State private var songForPlaylist: Song?
    @Environment(PlayerManager.self) private var player

    var body: some View {
        List {
          if !searchText.isEmpty {
            searchResults
          } else {
            Section {
                let p = design.prefs
                if p.showsInLibrary(.albums) {
                    NavigationLink { AlbumsView().swipeBackEnabled() } label: {
                        ListRow(title: "Álbumes", icon: "square.stack.fill", color: .orange)
                    }
                }
                if p.showsInLibrary(.artists) {
                    NavigationLink { ArtistsView() } label: {
                        ListRow(title: "Artistas", icon: "music.mic", color: .pink)
                    }
                }
                if p.showsInLibrary(.genres) {
                    NavigationLink { GroupListView(kind: .genre) } label: {
                        ListRow(title: "Géneros", icon: "guitars.fill", color: .mint)
                    }
                }
                if p.showsInLibrary(.years) {
                    NavigationLink { GroupListView(kind: .year) } label: {
                        ListRow(title: "Por año", icon: "calendar", color: .green)
                    }
                }
                if library.hideSingles && p.showsInLibrary(.singles) {
                    NavigationLink {
                        SongListView(title: library.singlesName, songs: library.singles,
                                     emptyText: loc("No hay canciones con el álbum «%@».", library.singlesName))
                    } label: {
                        ListRow(title: library.singlesName, icon: "music.note", color: .teal)
                    }
                }
            } header: {
                Text("Explorar")
            }

            Section {
                NavigationLink { SongsView() } label: {
                    ListRow(title: "Todas las canciones", icon: "music.note.list", color: .red)
                }
                NavigationLink {
                    SongListView(title: "Favoritas", songs: library.favoriteSongs,
                                 emptyText: "Toca el ❤️ en el reproductor para añadir canciones aquí.")
                } label: {
                    ListRow(title: "Favoritas", icon: "heart.fill", color: .red)
                }
                NavigationLink {
                    SongListView(title: "Agregadas recientemente", songs: library.recentlyAdded)
                } label: {
                    ListRow(title: "Agregadas recientemente", icon: "plus.circle.fill", color: .blue)
                }
                NavigationLink {
                    SongListView(title: "Reproducidas recientemente",
                                 songs: library.songs(withIDs: stats.recentlyPlayedIDs()),
                                 emptyText: "Aún no has escuchado nada.")
                } label: {
                    ListRow(title: "Reproducidas recientemente", icon: "clock.arrow.circlepath", color: .orange)
                }
                NavigationLink { StatsView() } label: {
                    ListRow(title: "Más reproducidas", icon: "flame.fill", color: .purple)
                }
                NavigationLink {
                    let played = stats.playedIDs()
                    SongListView(title: "No reproducidas",
                                 songs: library.songs.filter { !played.contains($0.id) })
                } label: {
                    ListRow(title: "No reproducidas", icon: "nosign", color: .gray)
                }
            } header: {
                Text("Canciones")
            }

            Section {
                ForEach(library.playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailView(playlistID: playlist.id)
                    } label: {
                        HStack(spacing: 14) {
                            PlaylistCoverView(playlist: playlist, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.name).font(.body.weight(.medium))
                                Text("\(library.songs(in: playlist).count) canciones")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            if let i = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                                library.deletePlaylists(at: IndexSet(integer: i))
                            }
                        } label: {
                            Label("Borrar lista", systemImage: "trash")
                        }
                    }
                }

                Button { showNew = true } label: {
                    Label("Nueva lista", systemImage: "plus")
                }
            } header: {
                Text("Tus listas")
            }

            Section {
                ForEach(library.smartLists) { list in
                    NavigationLink {
                        SmartListDetailView(listID: list.id)
                    } label: {
                        HStack(spacing: 14) {
                            IconTile(systemName: "wand.and.stars", color: .indigo, size: 34)
                            Text(list.name).font(.body.weight(.medium))
                        }
                        .padding(.vertical, 3)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            if let i = library.smartLists.firstIndex(where: { $0.id == list.id }) {
                                library.deleteSmartLists(at: IndexSet(integer: i))
                            }
                        } label: {
                            Label("Borrar lista", systemImage: "trash")
                        }
                    }
                }

                Button { newSmartList = SmartList() } label: {
                    Label("Nueva lista inteligente", systemImage: "plus")
                }
            } header: {
                Text("Listas inteligentes")
            }
          }
        }
        .listStyle(.insetGrouped)
        .pinnedSearch($searchText, prompt: "Buscar en Biblioteca", place: .library)
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .navigationTitle("Biblioteca")
        .navigationBarTitleDisplayMode(design.prefs.largeTitles ? .large : .inline)
        .sheet(item: $newSmartList) { list in
            SmartListEditor(list: list)
        }
        .alert("Nueva lista", isPresented: $showNew) {
            TextField("Nombre", text: $newName)
            Button("Crear") { library.createPlaylist(named: newName); newName = "" }
            Button("Cancelar", role: .cancel) { newName = "" }
        }
    }
}

extension ListsView {
    /// Lo que encuentra el buscador de Biblioteca: listas y canciones
    @ViewBuilder
    var searchResults: some View {
        let q = searchText
        let lists = library.playlists.filter { $0.name.localizedStandardContains(q) }
        let smart = library.smartLists.filter { $0.name.localizedStandardContains(q) }
        let songs = Array(library.search(q).prefix(50))
        if !lists.isEmpty || !smart.isEmpty {
            Section("Listas") {
                ForEach(smart) { list in
                    NavigationLink { SmartListDetailView(listID: list.id) } label: {
                        Label(list.name, systemImage: "wand.and.stars")
                    }
                }
                ForEach(lists) { playlist in
                    NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                        HStack(spacing: 12) {
                            PlaylistCoverView(playlist: playlist, size: 36)
                            Text(playlist.name)
                        }
                    }
                }
            }
        }
        if !songs.isEmpty {
            Section("Canciones") {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(songs, startAt: index, from: loc("Búsqueda: %@", q)) } label: {
                        SongRow(song: song)
                    }
                    .buttonStyle(.plain)
                    .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
                }
            }
        }
        if lists.isEmpty && smart.isEmpty && songs.isEmpty {
            Text("Sin resultados").foregroundStyle(.secondary)
        }
    }
}

private struct ListRow: View {
    let title: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemName: icon, color: color, size: 34)
            Text(ui: title).font(.body.weight(.medium))
        }
        .padding(.vertical, 3)
    }
}

/// Lista sencilla de canciones (favoritas, recientes…)
struct SongListView: View {
    let title: String
    let songs: [Song]
    var emptyText: String = "No hay canciones."
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?
    @State private var searchText = ""

    private var shown: [Song] {
        guard !searchText.isEmpty else { return songs }
        return songs.filter {
            $0.title.localizedStandardContains(searchText) || $0.artist.localizedStandardContains(searchText)
                || $0.album.localizedStandardContains(searchText)
        }
    }

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        List {
            if !songs.isEmpty {
                PlayShuffleButtons(songs: songs, name: loc(title))
                    .listRowSeparator(.hidden)
                    .reportsScrollTop()
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, song in
                Button { player.play(shown, startAt: index, from: loc(title)) } label: {
                    SongRow(song: song)
                }
                .buttonStyle(.plain)
                .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
            }
        }
        .listStyle(.plain)
        .pinnedSearch($searchText, prompt: "Buscar en esta lista", place: .songLists)
        .navigationTitle(loc(title))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .overlay {
            if songs.isEmpty {
                ContentUnavailableView(loc(title), systemImage: "music.note", description: Text(ui: emptyText))
            }
        }
    }
}
