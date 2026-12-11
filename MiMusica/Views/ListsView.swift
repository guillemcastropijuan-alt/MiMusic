import SwiftUI

/// Pestaña Listas: listas automáticas + tus playlists
struct ListsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @State private var showNew = false
    @State private var newName = ""
    @State private var newSmartList: SmartList?

    var body: some View {
        List {
            Section {
                NavigationLink { SongsView() } label: {
                    ListRow(title: "Todas las canciones", icon: "music.note.list")
                }
                NavigationLink {
                    SongListView(title: "Favoritas", songs: library.favoriteSongs,
                                 emptyText: "Toca el ❤️ en el reproductor para añadir canciones aquí.")
                } label: {
                    ListRow(title: "Favoritas", icon: "heart.fill")
                }
                NavigationLink {
                    SongListView(title: "Agregadas recientemente", songs: library.recentlyAdded)
                } label: {
                    ListRow(title: "Agregadas recientemente", icon: "clock.badge.plus")
                }
                NavigationLink {
                    SongListView(title: "Reproducidas recientemente",
                                 songs: library.songs(withIDs: stats.recentlyPlayedIDs()),
                                 emptyText: "Aún no has escuchado nada.")
                } label: {
                    ListRow(title: "Reproducidas recientemente", icon: "clock.arrow.circlepath")
                }
                NavigationLink { StatsView() } label: {
                    ListRow(title: "Más reproducidas", icon: "flame.fill")
                }
                NavigationLink {
                    let played = stats.playedIDs()
                    SongListView(title: "No reproducidas",
                                 songs: library.songs.filter { !played.contains($0.id) })
                } label: {
                    ListRow(title: "No reproducidas", icon: "nosign")
                }
                if library.hideSingles {
                    NavigationLink {
                        SongListView(title: library.singlesName, songs: library.singles,
                                     emptyText: "No hay canciones con el álbum «\(library.singlesName)».")
                    } label: {
                        ListRow(title: library.singlesName, icon: "music.note")
                    }
                }
                NavigationLink { GroupListView(kind: .year) } label: {
                    ListRow(title: "Por año", icon: "calendar")
                }
            }

            Section {
                ForEach(library.smartLists) { list in
                    NavigationLink {
                        SmartListDetailView(listID: list.id)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "wand.and.stars")
                                .font(.title3)
                                .frame(width: 30)
                            Text(list.name).font(.title3)
                        }
                    }
                }
                .onDelete { library.deleteSmartLists(at: $0) }

                Button { newSmartList = SmartList() } label: {
                    Label("Nueva lista inteligente", systemImage: "plus")
                }
            } header: {
                Text("Listas inteligentes").foregroundStyle(.tint)
            }

            Section {
                ForEach(library.playlists) { playlist in
                    NavigationLink {
                        PlaylistDetailView(playlistID: playlist.id)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "list.bullet")
                                .font(.title3)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playlist.name).font(.title3)
                                Text("\(library.songs(in: playlist).count) canciones")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { library.deletePlaylists(at: $0) }

                Button { showNew = true } label: {
                    Label("Nueva lista", systemImage: "plus")
                }
            } header: {
                Text("Tus listas de reproducción").foregroundStyle(.tint)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Listas")
        .navigationBarTitleDisplayMode(.inline)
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

private struct ListRow: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 30)
            Text(title).font(.title3)
        }
        .padding(.vertical, 4)
    }
}

/// Lista sencilla de canciones (favoritas, recientes…)
struct SongListView: View {
    let title: String
    let songs: [Song]
    var emptyText: String = "No hay canciones."
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?

    var body: some View {
        List {
            if !songs.isEmpty {
                PlayShuffleButtons(songs: songs, name: title)
                    .listRowSeparator(.hidden)
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button { player.play(songs, startAt: index, from: title) } label: {
                    SongRow(song: song)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    SongMenuItems(song: song, onAddToPlaylist: { songForPlaylist = song })
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .overlay {
            if songs.isEmpty {
                ContentUnavailableView(title, systemImage: "music.note", description: Text(emptyText))
            }
        }
    }
}
