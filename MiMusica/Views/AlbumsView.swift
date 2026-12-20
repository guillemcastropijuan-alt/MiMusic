import SwiftUI
import UniformTypeIdentifiers

struct AlbumsView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""
    @State private var showImporter = false
    @Environment(StatsStore.self) private var stats
    @AppStorage("albumSort") private var sortRaw = AlbumSort.name.rawValue
    @AppStorage("albumSortAscending") private var ascending = true

    var body: some View {
        let filtered = library.albums.filter {
            searchText.isEmpty ||
            $0.name.localizedStandardContains(searchText) ||
            $0.artist.localizedStandardContains(searchText)
        }
        let sort = AlbumSort(rawValue: sortRaw) ?? .name
        let albums = sort == .name && ascending ? filtered
            : sort.sorted(filtered, ascending: ascending,
                          playCounts: sort == .plays ? stats.playCounts() : [:],
                          lastPlayed: sort == .lastPlayed ? stats.lastPlayedDates() : [:])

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
        }
        .navigationTitle("Álbumes")
        .navigationBarTitleDisplayMode(design.prefs.largeTitles ? .large : .inline)
        .pinnedSearch($searchText, prompt: "Buscar álbum", place: .albums)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Ordenar por", selection: Binding(
                        get: { sortRaw },
                        set: { new in
                            // Al cambiar de criterio, su dirección más lógica
                            if new != sortRaw { ascending = (AlbumSort(rawValue: new) ?? .name).defaultAscending }
                            sortRaw = new
                        })) {
                        ForEach(AlbumSort.allCases) { s in
                            Label(s.name, systemImage: s.icon).tag(s.rawValue)
                        }
                    }
                    Divider()
                    Picker("Dirección", selection: $ascending) {
                        Text(sort.isText ? loc("A → Z") : loc("De menos a más")).tag(true)
                        Text(sort.isText ? loc("Z → A") : loc("De más a menos")).tag(false)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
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
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(alignment: skin == .vinyl ? .center : .leading, spacing: 4) {
            ArtworkView(song: album.coverSong, cornerRadius: skin.albumCorner)
                .shadow(color: .black.opacity(skin.albumShadow ? 0.15 : 0), radius: 6, y: 3)
                .overlay {
                    if skin == .vinyl {
                        // El agujero del disco
                        Circle().fill(Color(uiColor: .systemBackground)).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 0.5))
                    }
                }
            switch skin {
            case .spotify:
                Text(album.name).font(.footnote.weight(.bold)).lineLimit(1)
                Text(verbatim: loc("Álbum") + " · " + album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            case .musicolet:
                Text(album.name).font(.caption.weight(.medium)).lineLimit(2)
            case .vinyl:
                Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
                Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            default:
                Text(album.name).font(.footnote.weight(skin == .appleMusic ? .regular : .semibold)).lineLimit(1)
                Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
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
                header(album: album, entries: artistEntries, genre: genre, minutes: totalMinutes)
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

    @Environment(\.skin) private var skin

    @ViewBuilder
    private func header(album: Album, entries artistEntries: [ArtistEntry], genre: String?, minutes totalMinutes: Int) -> some View {
        switch skin {
        case .spotify: spotifyHeader(album: album, entries: artistEntries, minutes: totalMinutes)
        case .musicolet: musicoletHeader(album: album, entries: artistEntries, genre: genre, minutes: totalMinutes)
        case .vinyl: vinylHeader(album: album, entries: artistEntries, genre: genre, minutes: totalMinutes)
        default: classicHeader(album: album, entries: artistEntries, genre: genre, minutes: totalMinutes)
        }
    }

    /// El nombre del artista, que lleva a su página (o deja elegir si son varios)
    @ViewBuilder
    private func artistLink<L: View>(_ entries: [ArtistEntry], @ViewBuilder label: @escaping (Bool) -> L) -> some View {
        if entries.count == 1, let entry = entries.first {
            Button { openArtist = entry } label: { label(false) }.buttonStyle(.plain)
        } else if entries.count > 1 {
            Menu {
                ForEach(entries) { entry in Button(entry.name) { openArtist = entry } }
            } label: { label(true) }
            .buttonStyle(.plain)
        } else {
            label(false)
        }
    }

    private func meta(_ album: Album, genre: String?, minutes: Int) -> String {
        [album.year.map { String($0) }, genre, loc("%lld canciones", album.songs.count), loc("%lld min", minutes)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func classicHeader(album: Album, entries artistEntries: [ArtistEntry], genre: String?, minutes totalMinutes: Int) -> some View {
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
    }

    // Spotify: carátula, título a la izquierda, artista con su foto, y botón verde
    private func spotifyHeader(album: Album, entries: [ArtistEntry], minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ArtworkView(song: album.coverSong, size: 250, cornerRadius: 4)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 8)
            Text(album.name).font(.title.weight(.heavy)).foregroundStyle(.white)
            artistLink(entries) { _ in
                HStack(spacing: 8) {
                    ArtistPhotoView(name: entries.first?.name ?? album.artist, fallback: album.coverSong, size: 26)
                        .clipShape(Circle())
                    Text(album.artist).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                }
            }
            Text(verbatim: [loc("Álbum"), album.year.map { String($0) }, loc("%lld min", minutes)]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(.white.opacity(0.7))
            PlayShuffleButtons(songs: album.songs, name: album.name)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
    }

    // Musicolet: compacto, carátula a la izquierda y datos a la derecha
    private func musicoletHeader(album: Album, entries: [ArtistEntry], genre: String?, minutes: Int) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                ArtworkView(song: album.coverSong, size: 124, cornerRadius: 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text(album.name).font(.title3.weight(.bold)).foregroundStyle(.white).lineLimit(3)
                    artistLink(entries) { many in
                        HStack(spacing: 3) {
                            Text(album.artist).font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                            Image(systemName: many ? "chevron.down" : "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tint)
                        }
                    }
                    Text(verbatim: meta(album, genre: genre, minutes: minutes))
                        .font(.caption).foregroundStyle(.white.opacity(0.65))
                }
                Spacer(minLength: 0)
            }
            PlayShuffleButtons(songs: album.songs, name: album.name)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    // Vinilo: el disco asomando de su funda
    private func vinylHeader(album: Album, entries: [ArtistEntry], genre: String?, minutes: Int) -> some View {
        VStack(spacing: 10) {
            ZStack {
                DiscArt(song: album.coverSong, size: 200)
                    .offset(x: 62)
                ArtworkView(song: album.coverSong, size: 210, cornerRadius: 6)
                    .shadow(color: .black.opacity(0.4), radius: 14, x: 4, y: 8)
                    .offset(x: -40)
            }
            .frame(height: 230)
            .padding(.top, 14)
            Text(album.name).font(.system(.title, design: .rounded).weight(.heavy)).foregroundStyle(.white)
                .multilineTextAlignment(.center)
            artistLink(entries) { _ in
                Text(album.artist).font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(0.15)))
            }
            Text(verbatim: meta(album, genre: genre, minutes: minutes))
                .font(.footnote).foregroundStyle(.white.opacity(0.7))
            PlayShuffleButtons(songs: album.songs, name: album.name)
                .padding(.top, 6)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 20)
    }

    private func trackRow(album: Album, song: Song, index: Int) -> some View {
        let isCurrent = player.current?.id == song.id
        return Button { player.play(album.songs, startAt: index, from: album.name) } label: {
            HStack(spacing: 12) {
                if skin != .spotify {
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
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .lineLimit(1)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    if song.artist != album.artist || skin == .spotify {
                        Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if skin == .spotify {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary)
                } else {
                    Text(song.duration.mmss)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, skin == .musicolet ? 7 : 10)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .songMenu(song: song, onAddToPlaylist: { songForPlaylist = song })
        .overlay(alignment: .bottom) {
            if skin != .spotify && skin != .vinyl { Divider().padding(.leading, 54) }
        }
    }
}
