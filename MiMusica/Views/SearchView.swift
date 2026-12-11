import SwiftUI

/// Pestaña Buscar: canciones, álbumes y artistas a la vez
struct SearchView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    /// Lo que estás buscando se guarda aunque cierres la app
    @AppStorage("searchQuery") private var query = ""
    /// Búsquedas recientes (una por línea)
    @AppStorage("recentSearches") private var recentRaw = ""
    @State private var songForPlaylist: Song?

    private var recent: [String] {
        recentRaw.split(separator: "\n").map(String.init)
    }

    private func remember(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        var list = recent.filter { $0.caseInsensitiveCompare(t) != .orderedSame }
        list.insert(t, at: 0)
        recentRaw = list.prefix(20).joined(separator: "\n")
    }

    private func forget(_ text: String) {
        recentRaw = recent.filter { $0 != text }.joined(separator: "\n")
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = q.isEmpty ? [] : Array(library.search(q).prefix(100))
        let albums = q.isEmpty ? [] : Array(library.albums.filter {
            $0.name.localizedStandardContains(q) || $0.artist.localizedStandardContains(q)
        }.prefix(30))
        let artists = q.isEmpty ? [] : Array(library.artists(albumArtists: false).filter {
            $0.name.localizedStandardContains(q)
        }.prefix(20))

        List {
            if q.isEmpty && !recent.isEmpty {
                Section {
                    ForEach(recent, id: \.self) { item in
                        Button { query = item } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(.secondary)
                                Text(item).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) { forget(item) } label: {
                                Label("Quitar del historial", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Búsquedas recientes")
                        Spacer()
                        Button("Borrar") { recentRaw = "" }
                            .font(.footnote)
                            .textCase(nil)
                    }
                }
            }
            if !artists.isEmpty {
                Section("Artistas") {
                    ForEach(artists) { artist in
                        NavigationLink {
                            ArtistDetailView(artistID: artist.id, albumArtists: false)
                                .onAppear { remember(q) }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(song: artist.coverSong, size: 40, cornerRadius: 20)
                                Text(artist.name).lineLimit(1)
                            }
                        }
                    }
                }
            }
            if !albums.isEmpty {
                Section("Álbumes") {
                    ForEach(albums) { album in
                        NavigationLink {
                            AlbumDetailView(albumID: album.id)
                                .onAppear { remember(q) }
                        } label: {
                            HStack(spacing: 12) {
                                ArtworkView(song: album.coverSong, size: 40, cornerRadius: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.name).lineLimit(1)
                                    Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            if !songs.isEmpty {
                Section("Canciones") {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button { remember(q); player.play(songs, startAt: index, from: "Búsqueda: \(q)") } label: {
                            SongRow(song: song)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SongMenuItems(song: song, onAddToPlaylist: { songForPlaylist = song })
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Buscar")
        .navigationBarTitleDisplayMode(design.prefs.largeTitles ? .large : .inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Canciones, álbumes o artistas")
        .onSubmit(of: .search) { remember(q) }
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
        .overlay {
            if q.isEmpty && recent.isEmpty {
                ContentUnavailableView("Busca en tu música", systemImage: "magnifyingglass")
            } else if songs.isEmpty && albums.isEmpty && artists.isEmpty {
                ContentUnavailableView.search(text: q)
            }
        }
    }
}
