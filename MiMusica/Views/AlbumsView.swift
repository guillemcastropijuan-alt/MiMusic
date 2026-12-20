import SwiftUI
import UniformTypeIdentifiers

struct AlbumsView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""
    @State private var showImporter = false
    @State private var scroller = ScrollController()
    @AppStorage("scrollerOnLeft") private var scrollerOnLeft = false

    var body: some View {
        let albums = library.albums.filter {
            searchText.isEmpty ||
            $0.name.localizedStandardContains(searchText) ||
            $0.artist.localizedStandardContains(searchText)
        }

        let showSinglesTile = library.hideSingles && design.prefs.singlesInAlbums && !library.singles.isEmpty
            && (searchText.isEmpty || library.singlesName.localizedStandardContains(searchText))

        ScrollView {
            AlbumGrid(albums: albums,
                      columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                     count: max(2, min(4, design.prefs.albumColumns))),
                      singles: showSinglesTile ? library.singles : [],
                      singlesAtEnd: design.prefs.singlesAtEnd)
                .padding(10)
                .reportsScrollTop()
                .background(ScrollControllerLink(controller: scroller).frame(width: 0, height: 0))
        }
        .overlay {
            if albums.count > 12 {
                FastScroller(controller: scroller, label: { f in
                    let i = min(albums.count - 1, max(0, Int((f * CGFloat(albums.count - 1)).rounded())))
                    let first = albums[i].name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
                    return first.isEmpty ? "#" : first
                }, onLeft: scrollerOnLeft)
            }
        }
        .navigationTitle("Álbumes")
        .navigationBarTitleDisplayMode(design.prefs.largeTitles ? .large : .inline)
        .pinnedSearch($searchText, prompt: "Buscar álbum", place: .albums)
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
                    Text("Importa canciones desde Archivos o pásalas desde el ordenador a la carpeta «My Music».")
                } actions: {
                    Button("Importar canciones") { showImporter = true }
                        .buttonStyle(.borderedProminent)
                }
            } else if albums.isEmpty && !showSinglesTile {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

/// Cuadrícula de álbumes reutilizable
struct AlbumGrid: View {
    let albums: [Album]
    var columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
    /// Si no está vacío, primera casilla "Singles"
    var singles: [Song] = []
    var singlesAtEnd = false
    /// Dentro de una List, cada NavigationLink de la cuadrícula se abriría a la vez
    /// (tocar uno abría todos los álbumes). Ahí se usa esto y la pantalla abre el álbum.
    var openAlbum: Binding<String?>? = nil
    @Environment(LibraryStore.self) private var library

    var body: some View {
        LazyVGrid(columns: columns, spacing: 18) {
            if !singles.isEmpty && !singlesAtEnd { singlesTile }
            albumCells
            if !singles.isEmpty && singlesAtEnd { singlesTile }
        }
    }

    private var singlesTile: some View {
                NavigationLink {
                    SongListView(title: library.singlesName, songs: singles)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        ZStack {
                            LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                            VStack(spacing: 4) {
                                Image(systemName: "music.note.list").font(.title.weight(.bold))
                                Text(library.singlesName).font(.caption.weight(.heavy))
                            }
                            .foregroundStyle(.white)
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                        Text(library.singlesName).font(.footnote.weight(.semibold)).lineLimit(1)
                        Text("\(singles.count) canciones").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
    }

    @ViewBuilder
    private var albumCells: some View {
            ForEach(albums) { album in
                if let openAlbum {
                    Button {
                        openAlbum.wrappedValue = album.id
                    } label: {
                        AlbumCell(album: album)
                    }
                    .buttonStyle(.plain)
                } else {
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
        VStack(alignment: .leading, spacing: 4) {
            ArtworkView(song: album.coverSong, cornerRadius: 10)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct AlbumDetailView: View {
    let albumID: String
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @State private var songForPlaylist: Song?
    @State private var searchText = ""
    @State private var openArtist: ArtistEntry?

    private func artistLabel(_ text: String, many: Bool) -> some View {
        HStack(spacing: 4) {
            Text(text).foregroundStyle(.white)
            Image(systemName: many ? "chevron.down" : "chevron.right").font(.caption.weight(.bold))
                .foregroundStyle(.tint)
                .frame(width: 28, height: 28)
        }
        .font(.title3.weight(.medium))
        .multilineTextAlignment(.center)
        // Toda la zona se puede tocar, también la flechita y un poco alrededor
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    private func matches(_ song: Song) -> Bool {
        searchText.isEmpty || song.title.localizedStandardContains(searchText)
            || song.artist.localizedStandardContains(searchText)
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let album = library.album(withID: albumID) {
            let totalMinutes = Int(album.songs.reduce(0) { $0 + $1.duration } / 60)
            let genre = album.songs.compactMap(\.genre).first
            // Artistas del álbum (si es compartido, cada uno por separado)
            let allArtists = library.artists(albumArtists: true) + library.artists(albumArtists: false)
            let artistEntries: [ArtistEntry] = library.splitArtists(album.artist).compactMap { name in
                allArtists.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            }
            ColorHeaderScroll(song: album.coverSong, key: album.id) {
                // Cabecera: carátula, nombre, artista (se puede tocar) y datos
                VStack(spacing: 8) {
                    ArtworkView(song: album.coverSong, size: 230, cornerRadius: 14)
                        .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                    Text(album.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    if artistEntries.count == 1, let entry = artistEntries.first {
                        Button { openArtist = entry } label: {
                            artistLabel(album.artist, many: false)
                        }
                        .buttonStyle(.plain)
                    } else if artistEntries.count > 1 {
                        // Álbum compartido: eliges a qué artista ir
                        Menu {
                            ForEach(artistEntries) { entry in
                                Button(entry.name) { openArtist = entry }
                            }
                        } label: {
                            artistLabel(album.artist, many: true)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(album.artist)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                    }
                    Text([album.year.map { String($0) }, genre,
                          loc("%lld canciones", album.songs.count), loc("%lld min", totalMinutes)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    PlayShuffleButtons(songs: album.songs, name: album.name)
                        .padding(.top, 10)
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 20)
            } content: {
                // Si el álbum tiene varios discos, cada uno en su apartado
                let discs = Array(Set(album.songs.map { $0.discNumber ?? 1 })).sorted()
                if discs.count > 1 {
                    ForEach(discs, id: \.self) { disc in
                        Section {
                            ForEach(Array(album.songs.enumerated()).filter { ($0.element.discNumber ?? 1) == disc && matches($0.element) },
                                    id: \.element.id) { index, song in
                                trackRow(album: album, song: song, index: index)
                            }
                        } header: {
                            ScrollSectionHeader(title: loc("Disco %lld", disc), icon: "opticaldisc")
                        }
                    }
                } else {
                    ForEach(Array(album.songs.enumerated()).filter { matches($0.element) }, id: \.element.id) { index, song in
                        trackRow(album: album, song: song, index: index)
                    }
                }
            }
            .navigationDestination(item: $openArtist) { entry in
                ArtistDetailView(artistID: entry.id, albumArtists: library.artists(albumArtists: true).contains { $0.id == entry.id })
            }
            .pinnedSearch($searchText, prompt: "Buscar en este álbum", place: .albumDetail)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { router.editTags(album.songs) } label: {
                            Label("Editar etiquetas", systemImage: "tag")
                        }
                        Button { router.changeArtwork(album.songs) } label: {
                            Label("Cambiar carátula del álbum", systemImage: "photo")
                        }
                    } label: {
                        Label("Editar álbum", systemImage: "pencil")
                            .foregroundStyle(.white)
                    }
                    .tint(.white)
                }
            }
            .sheet(item: $songForPlaylist) { song in
                AddToPlaylistSheet(songIDs: [song.id])
            }
        } else {
            ContentUnavailableView("Álbum no encontrado", systemImage: "opticaldisc")
        }
    }

    private func trackRow(album: Album, song: Song, index: Int) -> some View {
        let isCurrent = player.current?.id == song.id
        return Button { player.play(album.songs, startAt: index, from: album.name) } label: {
            HStack(spacing: 12) {
                Group {
                    if isCurrent {
                        PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(.tint)
                    } else {
                        Text(song.trackNumber.map { "\($0)" } ?? "–")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .lineLimit(1)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    if song.artist != album.artist {
                        Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Text(song.duration.mmss)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
        .overlay(alignment: .bottom) {
            Divider().padding(.leading, 54)
        }
    }
}
