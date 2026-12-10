import SwiftUI

struct AlbumsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        let albums = library.albums.filter {
            searchText.isEmpty ||
            $0.name.localizedStandardContains(searchText) ||
            $0.artist.localizedStandardContains(searchText)
        }

        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(albums) { album in
                    NavigationLink {
                        AlbumDetailView(albumName: album.name)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ArtworkView(song: album.coverSong, cornerRadius: 10)
                            Text(album.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
        .navigationTitle("Álbumes")
        .searchable(text: $searchText, prompt: "Buscar álbumes")
        .overlay {
            if library.songs.isEmpty {
                ContentUnavailableView("Sin álbumes", systemImage: "square.stack",
                                       description: Text("Añade canciones y aparecerán aquí agrupadas."))
            } else if albums.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

struct AlbumDetailView: View {
    let albumName: String
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?

    var body: some View {
        if let album = library.albums.first(where: { $0.name == albumName }) {
            List {
                VStack(spacing: 10) {
                    ArtworkView(song: album.coverSong, size: 220, cornerRadius: 12)
                        .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                    Text(album.name).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(album.artist).font(.title3).foregroundStyle(.tint)
                    PlayShuffleButtons(songs: album.songs).padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)

                ForEach(Array(album.songs.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(album.songs, startAt: index) } label: {
                        HStack(spacing: 12) {
                            Text(song.trackNumber.map { "\($0)" } ?? "–")
                                .foregroundStyle(.secondary)
                                .frame(width: 24)
                            Text(song.title)
                                .lineLimit(1)
                                .foregroundStyle(player.current?.id == song.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            Spacer()
                            Text(song.duration.mmss)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        SongMenuItems(song: song, onAddToPlaylist: { songForPlaylist = song })
                    }
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $songForPlaylist) { song in
                AddToPlaylistSheet(songIDs: [song.id])
            }
        } else {
            ContentUnavailableView("Álbum no encontrado", systemImage: "square.stack")
        }
    }
}
