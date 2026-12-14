import PhotosUI
import SwiftUI

/// Pestaña Artistas: "Artistas" (de cada canción) y "Artistas de álbum".
/// Las colaboraciones salen dentro de cada artista por separado.
struct ArtistsView: View {
    @Environment(LibraryStore.self) private var library
    /// Ajustes: qué tipo sale primero (a la izquierda y al abrir)
    @AppStorage("artistsAlbumFirst") private var albumFirst = true
    @State private var chosen: Bool?
    @State private var searchText = ""

    private var albumArtists: Bool { chosen ?? albumFirst }

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        let artists = library.artists(albumArtists: albumArtists).filter {
            searchText.isEmpty || $0.name.localizedStandardContains(searchText)
        }

        List {
            Picker("Tipo", selection: Binding(get: { albumArtists }, set: { chosen = $0 })) {
                if albumFirst {
                    Text("Artistas de álbum").tag(true)
                    Text("Artistas").tag(false)
                } else {
                    Text("Artistas").tag(false)
                    Text("Artistas de álbum").tag(true)
                }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            .reportsScrollTop()

            ForEach(artists) { artist in
                NavigationLink {
                    ArtistDetailView(artistID: artist.id, albumArtists: albumArtists)
                } label: {
                    HStack(spacing: 12) {
                        ArtistPhotoView(name: artist.name, fallback: artist.coverSong, size: 52)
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
        .pinnedSearch($searchText, prompt: albumArtists ? "Buscar artista de álbum" : "Buscar artista", place: .artists)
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
        let a = albums == 1 ? loc("1 álbum") : loc("%lld álbumes", albums)
        let c = songs == 1 ? loc("1 canción") : loc("%lld canciones", songs)
        return a + " · " + c
    }
}

struct ArtistDetailView: View {
    let artistID: String
    let albumArtists: Bool
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var photoTarget = ""
    @State private var openAlbumID: String?

    var body: some View {
        bodyContent
            .swipeBackEnabled()
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                let name = photoTarget
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        ArtistPhotoStore.shared.setCustom(data, for: name)
                    }
                    photoItem = nil
                }
            }
    }

    @ViewBuilder
    private func photoMenu(_ name: String) -> some View {
        Button {
            photoTarget = name
            showPhotoPicker = true
        } label: { Label("Elegir foto", systemImage: "photo") }
        Button {
            ArtistPhotoStore.shared.searchAgain(for: name)
        } label: { Label("Buscar en internet", systemImage: "arrow.clockwise") }
        Button(role: .destructive) {
            ArtistPhotoStore.shared.remove(for: name)
        } label: { Label("Quitar foto", systemImage: "trash") }
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let artist = library.artists(albumArtists: albumArtists).first(where: { $0.id == artistID }) {
            ColorHeaderScroll(song: artist.coverSong, key: "artist:" + artist.name) {
                // Cabecera
                VStack(spacing: 8) {
                    ArtistPhotoView(name: artist.name, fallback: artist.coverSong, size: 170)
                        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
                        .contextMenu { photoMenu(artist.name) }
                        .padding(.top, 24)
                        .padding(.bottom, 6)
                    Text(artist.name)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                        .lineLimit(2)
                    Text(verbatim: (artist.albums.count == 1 ? loc("1 álbum") : loc("%lld álbumes", artist.albums.count))
                         + " · " + (artist.songs.count == 1 ? loc("1 canción") : loc("%lld canciones", artist.songs.count)))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    PlayShuffleButtons(songs: artist.songs, name: artist.name)
                        .padding(.top, 10)
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 20)
            } content: {
                if !artist.albums.isEmpty {
                    ScrollSectionHeader(title: loc("Álbumes"))
                    AlbumGrid(albums: artist.albums, openAlbum: $openAlbumID)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }

                // Singles del artista, entre los álbumes y todas las canciones
                let singles = artist.songs.filter { library.isSingle($0) }
                if !singles.isEmpty {
                    Section {
                        ForEach(Array(singles.enumerated()), id: \.element.id) { index, song in
                            Button { player.play(singles, startAt: index, from: artist.name + " · " + library.singlesName) } label: {
                                SongRow(song: song)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
                            .overlay(alignment: .bottom) { Divider().padding(.leading, 76) }
                        }
                    } header: {
                        ScrollSectionHeader(title: library.singlesName)
                    }
                }

                Section {
                    ForEach(Array(artist.songs.enumerated()), id: \.element.id) { index, song in
                        Button { player.play(artist.songs, startAt: index, from: artist.name) } label: {
                            SongRow(song: song)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
                        .overlay(alignment: .bottom) { Divider().padding(.leading, 76) }
                    }
                } header: {
                    ScrollSectionHeader(title: loc("Canciones"))
                }
            }
            .navigationTitle(artist.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $openAlbumID) { id in
                AlbumDetailView(albumID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        photoMenu(artist.name)
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .foregroundStyle(.white)
                    }
                }
            }
            .sheet(item: $songForPlaylist) { song in
                AddToPlaylistSheet(songIDs: [song.id])
            }
        } else {
            ContentUnavailableView("Artista no encontrado", systemImage: "person")
        }
    }
}
