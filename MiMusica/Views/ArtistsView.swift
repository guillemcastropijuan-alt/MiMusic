import SwiftUI

/// Pestaña Artistas: "Artistas" (de cada canción) y "Artistas de álbum".
/// Las colaboraciones salen dentro de cada artista por separado.
struct ArtistsView: View {
    @Environment(LibraryStore.self) private var library
    @AppStorage("artistsShowAlbumArtists") private var albumArtists = true
    @State private var searchText = ""

    var body: some View {
        let artists = library.artists(albumArtists: albumArtists).filter {
            searchText.isEmpty || $0.name.localizedStandardContains(searchText)
        }

        List {
            Picker("Tipo", selection: $albumArtists) {
                Text("Artistas").tag(false)
                Text("Artistas de álbum").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            ForEach(artists) { artist in
                NavigationLink {
                    ArtistDetailView(artistID: artist.id, albumArtists: albumArtists)
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(song: artist.coverSong, size: 52, cornerRadius: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist.name).font(.headline).lineLimit(1)
                            Text(subtitle(artist))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(albumArtists ? "Artistas de álbum" : "Artistas")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: albumArtists ? "Buscar artista de álbum" : "Buscar artista")
        .overlay {
            if library.songs.isEmpty {
                ContentUnavailableView("Aún no hay música", systemImage: "person")
            } else if artists.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }

    private func subtitle(_ artist: ArtistEntry) -> String {
        let albums = artist.albums.count
        let songs = artist.songs.count
        return "\(albums) \(albums == 1 ? "álbum" : "álbumes") · \(songs) \(songs == 1 ? "canción" : "canciones")"
    }
}

struct ArtistDetailView: View {
    let artistID: String
    let albumArtists: Bool
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?

    var body: some View {
        if let artist = library.artists(albumArtists: albumArtists).first(where: { $0.id == artistID }) {
            List {
                // Cabecera
                VStack(spacing: 8) {
                    ArtworkView(song: artist.coverSong, size: 170, cornerRadius: 85)
                        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
                        .padding(.top, 24)
                        .padding(.bottom, 6)
                    Text(artist.name)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                        .lineLimit(2)
                    Text("\(artist.albums.count) \(artist.albums.count == 1 ? "álbum" : "álbumes") · \(artist.songs.count) canciones")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    PlayShuffleButtons(songs: artist.songs, name: artist.name)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) {
                    ArtworkBackdrop(song: artist.coverSong)
                        .frame(height: 320)
                        .opacity(0.7)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

                if !artist.albums.isEmpty {
                    Section("Álbumes") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(artist.albums) { album in
                                    NavigationLink {
                                        AlbumDetailView(albumID: album.id)
                                    } label: {
                                        AlbumCell(album: album).frame(width: 120)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }
                }

                Section("Canciones") {
                    ForEach(Array(artist.songs.enumerated()), id: \.element.id) { index, song in
                        Button { player.play(artist.songs, startAt: index, from: artist.name) } label: {
                            SongRow(song: song)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SongMenuItems(song: song, onAddToPlaylist: { songForPlaylist = song })
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(artist.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $songForPlaylist) { song in
                AddToPlaylistSheet(songIDs: [song.id])
            }
        } else {
            ContentUnavailableView("Artista no encontrado", systemImage: "person")
        }
    }
}
