import SwiftUI
import UniformTypeIdentifiers

struct AlbumsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""
    @State private var showImporter = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        let albums = library.albums.filter {
            searchText.isEmpty ||
            $0.name.localizedStandardContains(searchText) ||
            $0.artist.localizedStandardContains(searchText)
        }

        ScrollView {
            AlbumGrid(albums: albums, columns: columns)
                .padding(10)
        }
        .navigationTitle("Álbumes")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Buscar álbum")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: { Image(systemName: "plus") }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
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
            } else if albums.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

/// Cuadrícula de álbumes reutilizable
struct AlbumGrid: View {
    let albums: [Album]
    var columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            ForEach(albums) { album in
                NavigationLink {
                    AlbumDetailView(albumID: album.id)
                } label: {
                    AlbumCell(album: album)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct AlbumCell: View {
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ArtworkView(song: album.coverSong, cornerRadius: 8)
            Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct AlbumDetailView: View {
    let albumID: String
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?

    var body: some View {
        if let album = library.album(withID: albumID) {
            List {
                VStack(spacing: 10) {
                    ArtworkView(song: album.coverSong, size: 220, cornerRadius: 12)
                        .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                    Text(album.name).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(album.artist).font(.title3).foregroundStyle(.tint)
                    if let year = album.year {
                        Text("\(String(year)) · \(album.songs.count) canciones")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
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
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .lineLimit(1)
                                    .foregroundStyle(player.current?.id == song.id ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                                if song.artist != album.artist {
                                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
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
            ContentUnavailableView("Álbum no encontrado", systemImage: "opticaldisc")
        }
    }
}
