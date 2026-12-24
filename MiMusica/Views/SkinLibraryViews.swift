import SwiftUI

// Biblioteca rehecha para cada diseño. Las funciones son las mismas que la original
// (playlists, listas inteligentes, álbumes, artistas, géneros, favoritas…), pero cada
// una se ve como la app en la que se inspira.

// MARK: - Piezas compartidas

/// Carátula como disco de vinilo (redonda, con surcos y agujero), sin girar
struct DiscArt: View {
    let song: Song?
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.08))
            ForEach(0..<3, id: \.self) { i in
                Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
                    .padding(size * (0.04 + CGFloat(i) * 0.05))
            }
            ArtworkView(song: song, size: size * 0.62, cornerRadius: size)
            Circle().fill(Color(uiColor: .systemBackground)).frame(width: size * 0.08, height: size * 0.08)
        }
        .frame(width: size, height: size)
    }
}

/// Álbumes con alguna canción añadida hace poco (los más nuevos primero)
@MainActor
func recentlyAddedAlbums(_ library: LibraryStore, limit: Int) -> [Album] {
    var seen = Set<String>()
    var keys: [String] = []
    for s in library.recentlyAdded {
        let key = s.album
        if seen.insert(key).inserted { keys.append(key) }
        if keys.count >= limit * 2 { break }
    }
    let albums = library.albums
    return keys.compactMap { k in albums.first { $0.name == k } }.prefix(limit).map { $0 }
}

/// Lo que se puede abrir desde la biblioteca (mismos destinos en todos los diseños)
enum LibraryDestination: Hashable {
    case albums, artists, genres, years, singles, allSongs, favorites, recentAdded, recentPlayed, mostPlayed, notPlayed
}

struct LibraryDestinationView: View {
    let destination: LibraryDestination
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats

    var body: some View {
        switch destination {
        case .albums: AlbumsView().swipeBackEnabled()
        case .artists: ArtistsView()
        case .genres: GroupListView(kind: .genre)
        case .years: GroupListView(kind: .year)
        case .singles:
            SongListView(title: library.singlesName, songs: library.singles,
                         emptyText: loc("No hay canciones con el álbum «%@».", library.singlesName))
        case .allSongs: SongsView()
        case .favorites:
            SongListView(title: "Favoritas", songs: library.favoriteSongs,
                         emptyText: "Toca el ❤️ en el reproductor para añadir canciones aquí.")
        case .recentAdded: SongListView(title: "Agregadas recientemente", songs: library.recentlyAdded)
        case .recentPlayed:
            SongListView(title: "Reproducidas recientemente",
                         songs: library.songs(withIDs: stats.recentlyPlayedIDs()),
                         emptyText: "Aún no has escuchado nada.")
        case .mostPlayed: StatsView()
        case .notPlayed:
            let played = stats.playedIDs()
            SongListView(title: "No reproducidas", songs: library.songs.filter { !played.contains($0.id) })
        }
    }
}

// MARK: - Tipo Spotify: "Tu biblioteca" con filtros en chips y una sola lista

struct SpotifyLibraryView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @State private var filter: Filter?
    @State private var showNew = false
    @State private var newSmartList: SmartList?
    @Environment(Router.self) private var router

    enum Filter: String, CaseIterable, Identifiable {
        case playlists, albums, artists
        var id: String { rawValue }
        var name: String {
            switch self {
            case .playlists: return loc("Playlists")
            case .albums: return loc("Álbumes")
            case .artists: return loc("Artistas")
            }
        }
    }

    var body: some View {
        let p = design.prefs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Cabecera: perfil, título, buscar y añadir
                HStack(spacing: 12) {
                    ProfileButton(size: 32, color: .orange)
                    Text("Tu biblioteca").font(.title2.weight(.bold))
                    Spacer()
                    Button { router.select(.search) } label: {
                        Image(systemName: "magnifyingglass").font(.title3.weight(.semibold))
                    }
                    Menu {
                        Button { showNew = true } label: { Label("Nueva lista", systemImage: "music.note.list") }
                        Button { if PlusStore.shared.require() { newSmartList = SmartList() } } label: { Label("Nueva lista inteligente", systemImage: "wand.and.stars") }
                    } label: {
                        Image(systemName: "plus").font(.title2.weight(.regular))
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                // Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if filter != nil {
                            Button { withAnimation(.snappy) { filter = nil } } label: {
                                Image(systemName: "xmark").font(.caption.weight(.bold))
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(Color.primary.opacity(0.1)))
                            }
                        }
                        ForEach(Filter.allCases.filter { filter == nil || filter == $0 }) { f in
                            Button { withAnimation(.snappy) { filter = (filter == f ? nil : f) } } label: {
                                Text(verbatim: f.name)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(Capsule().fill(filter == f ? Color.green : Color.primary.opacity(0.1)))
                                    .foregroundStyle(filter == f ? Color.black : Color.primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 8)
                .reportsScrollTop()

                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.arrow.down").font(.caption.weight(.bold))
                    Text("Recientes").font(.footnote.weight(.semibold))
                    Spacer()
                    Image(systemName: "square.grid.2x2").font(.footnote)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)

                LazyVStack(alignment: .leading, spacing: 4) {
                    if filter == nil || filter == .playlists {
                        NavigationLink { LibraryDestinationView(destination: .favorites) } label: {
                            row(title: loc("Canciones que te gustan"),
                                subtitle: "📌 " + loc("Playlist") + " · " + loc("%lld canciones", library.favoriteSongs.count)) {
                                LinearGradient(colors: [Color(red: 0.27, green: 0.17, blue: 0.85), Color(red: 0.55, green: 0.8, blue: 0.78)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .overlay(Image(systemName: "heart.fill").font(.title3).foregroundStyle(.white))
                            }
                        }
                        ForEach(library.playlists) { playlist in
                            NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                                row(title: playlist.name,
                                    subtitle: loc("Playlist") + " · " + loc("%lld canciones", library.songs(in: playlist).count)) {
                                    PlaylistCoverView(playlist: playlist, size: 60)
                                }
                            }
                        }
                        ForEach(library.smartLists) { list in
                            NavigationLink { SmartListDetailView(listID: list.id) } label: {
                                row(title: list.name, subtitle: loc("Lista inteligente")) {
                                    LinearGradient(colors: [.indigo, .purple], startPoint: .top, endPoint: .bottom)
                                        .overlay(Image(systemName: "wand.and.stars").font(.title3).foregroundStyle(.white))
                                }
                            }
                        }
                    }
                    if filter == nil || filter == .artists, p.showsInLibrary(.artists) {
                        ForEach(library.artists(albumArtists: true).prefix(filter == nil ? 8 : 500)) { artist in
                            NavigationLink {
                                ArtistDetailView(artistID: artist.id, albumArtists: true)
                            } label: {
                                row(title: artist.name, subtitle: loc("Artista"), circle: true) {
                                    ArtistPhotoView(name: artist.name, fallback: artist.coverSong, size: 60)
                                }
                            }
                        }
                    }
                    if filter == nil || filter == .albums, p.showsInLibrary(.albums) {
                        let albums = filter == nil ? recentlyAddedAlbums(library, limit: 12) : library.albums
                        ForEach(albums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                row(title: album.name, subtitle: loc("Álbum") + " · " + album.artist) {
                                    ArtworkView(song: album.coverSong, size: 60, cornerRadius: 0)
                                }
                            }
                        }
                    }
                    if filter == nil {
                        Text("Más").font(.headline).padding(.top, 18).padding(.bottom, 4)
                        ForEach(moreLinks, id: \.0) { item in
                            NavigationLink { LibraryDestinationView(destination: item.0) } label: {
                                row(title: loc(item.1), subtitle: nil) {
                                    Color.primary.opacity(0.08)
                                        .overlay(Image(systemName: item.2).font(.title3).foregroundStyle(.secondary))
                                }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNew) {
            NewPlaylistSheet(title: "Nueva lista") { _ = library.createPlaylist(named: $0) }
        }
        .sheet(item: $newSmartList) { SmartListEditor(list: $0) }
    }

    private var moreLinks: [(LibraryDestination, String, String)] {
        let p = design.prefs
        var out: [(LibraryDestination, String, String)] = [
            (.allSongs, "Todas las canciones", "music.note.list"),
            (.recentAdded, "Agregadas recientemente", "plus.circle"),
            (.recentPlayed, "Reproducidas recientemente", "clock.arrow.circlepath"),
            (.mostPlayed, "Más reproducidas", "flame"),
        ]
        if p.showsInLibrary(.genres) { out.append((.genres, "Géneros", "guitars")) }
        if p.showsInLibrary(.years) { out.append((.years, "Por año", "calendar")) }
        if library.hideSingles && p.showsInLibrary(.singles) { out.append((.singles, library.singlesName, "music.note")) }
        return out
    }

    private func row<Art: View>(title: String, subtitle: String?, circle: Bool = false,
                                @ViewBuilder art: () -> Art) -> some View {
        HStack(spacing: 12) {
            art()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: circle ? 30 : 3, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.body.weight(.medium)).lineLimit(1)
                if let subtitle {
                    Text(verbatim: subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Tipo Apple Music: categorías con iconos de color y "Añadido recientemente"

struct AppleLibraryView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @State private var showNew = false
    @State private var newSmartList: SmartList?

    var body: some View {
        let p = design.prefs
        let recent = recentlyAddedAlbums(library, limit: 12)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    category(.favorites, "Favoritas", "heart")
                    if p.showsInLibrary(.artists) { category(.artists, "Artistas", "music.mic") }
                    if p.showsInLibrary(.albums) { category(.albums, "Álbumes", "square.stack") }
                    category(.allSongs, "Canciones", "music.note")
                    if p.showsInLibrary(.genres) { category(.genres, "Géneros", "guitars") }
                    if p.showsInLibrary(.years) { category(.years, "Por año", "calendar") }
                    if library.hideSingles && p.showsInLibrary(.singles) { category(.singles, library.singlesName, "music.note.house") }
                    category(.mostPlayed, "Más reproducidas", "flame")
                    category(.recentPlayed, "Reproducidas recientemente", "clock")
                }
                .reportsScrollTop()

                if !library.playlists.isEmpty || !library.smartLists.isEmpty {
                    sectionTitle("Playlists")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(library.playlists) { playlist in
                                NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        PlaylistCoverView(playlist: playlist, size: 150)
                                        Text(playlist.name).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(verbatim: loc("%lld canciones", library.songs(in: playlist).count))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(width: 150)
                                }
                            }
                            ForEach(library.smartLists) { list in
                                NavigationLink { SmartListDetailView(listID: list.id) } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(LinearGradient(colors: [.pink, .red], startPoint: .top, endPoint: .bottom))
                                            .overlay(Image(systemName: "gearshape.2.fill").font(.largeTitle).foregroundStyle(.white))
                                            .frame(width: 150, height: 150)
                                        Text(list.name).font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("Lista inteligente").font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(width: 150)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                    }
                    .blocksTabSwipe()
                }

                if !recent.isEmpty {
                    sectionTitle("Añadido recientemente")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 18) {
                        ForEach(recent) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                AlbumCell(album: album)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
        .navigationTitle("Biblioteca")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showNew = true } label: { Label("Nueva lista", systemImage: "music.note.list") }
                    Button { if PlusStore.shared.require() { newSmartList = SmartList() } } label: { Label("Nueva lista inteligente", systemImage: "gearshape.2") }
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) { ProfileButton(size: 30, color: .pink) }
        }
        .sheet(isPresented: $showNew) {
            NewPlaylistSheet(title: "Nueva lista") { _ = library.createPlaylist(named: $0) }
        }
        .sheet(item: $newSmartList) { SmartListEditor(list: $0) }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(ui: text).font(.title2.bold()).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 10)
    }

    private func category(_ d: LibraryDestination, _ title: String, _ icon: String) -> some View {
        NavigationLink { LibraryDestinationView(destination: d) } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 30)
                Text(ui: title)
                    .font(.title3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Divider().padding(.leading, 64) }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Vinilo: burbujas de categorías y estanterías de discos

struct VinylLibraryView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @State private var showNew = false
    @State private var newSmartList: SmartList?

    var body: some View {
        let p = design.prefs
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Burbujas
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        if p.showsInLibrary(.albums) { bubble(.albums, "Álbumes", "square.stack.fill", .orange) }
                        if p.showsInLibrary(.artists) { bubble(.artists, "Artistas", "music.mic", .pink) }
                        bubble(.allSongs, "Canciones", "music.note", .red)
                        bubble(.favorites, "Favoritas", "heart.fill", .purple)
                        if p.showsInLibrary(.genres) { bubble(.genres, "Géneros", "guitars.fill", .mint) }
                        if p.showsInLibrary(.years) { bubble(.years, "Por año", "calendar", .green) }
                        bubble(.mostPlayed, "Más reproducidas", "flame.fill", .indigo)
                        bubble(.recentPlayed, "Reproducidas recientemente", "clock.fill", .teal)
                        if library.hideSingles && p.showsInLibrary(.singles) { bubble(.singles, library.singlesName, "music.note.house.fill", .cyan) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                }
                .blocksTabSwipe()
                .reportsScrollTop()

                let recent = recentlyAddedAlbums(library, limit: 12)
                if !recent.isEmpty {
                    shelf("Recién añadidos") {
                        ForEach(recent) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                VStack(spacing: 6) {
                                    DiscArt(song: album.coverSong, size: 130)
                                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                                    Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
                                    Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 130)
                            }
                        }
                    }
                }

                shelf("Tus listas") {
                    ForEach(library.playlists) { playlist in
                        NavigationLink { PlaylistDetailView(playlistID: playlist.id) } label: {
                            VStack(spacing: 6) {
                                PlaylistCoverView(playlist: playlist, size: 120)
                                    .clipShape(Circle())
                                Text(playlist.name).font(.footnote.weight(.semibold)).lineLimit(1)
                            }
                            .frame(width: 120)
                        }
                    }
                    ForEach(library.smartLists) { list in
                        NavigationLink { SmartListDetailView(listID: list.id) } label: {
                            VStack(spacing: 6) {
                                Circle().fill(LinearGradient(colors: [.purple, .indigo], startPoint: .top, endPoint: .bottom))
                                    .overlay(Image(systemName: "wand.and.stars").font(.largeTitle).foregroundStyle(.white))
                                    .frame(width: 120, height: 120)
                                Text(list.name).font(.footnote.weight(.semibold)).lineLimit(1)
                            }
                            .frame(width: 120)
                        }
                    }
                    Button { showNew = true } label: {
                        VStack(spacing: 6) {
                            Circle().strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
                                .foregroundStyle(.secondary)
                                .overlay(Image(systemName: "plus").font(.largeTitle).foregroundStyle(.tint))
                                .frame(width: 120, height: 120)
                            Text("Nueva lista").font(.footnote.weight(.semibold))
                        }
                        .frame(width: 120)
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.bottom, 24)
        }
        .navigationTitle("Biblioteca")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showNew = true } label: { Label("Nueva lista", systemImage: "music.note.list") }
                    Button { if PlusStore.shared.require() { newSmartList = SmartList() } } label: { Label("Nueva lista inteligente", systemImage: "wand.and.stars") }
                } label: { Image(systemName: "plus.circle.fill").font(.title3) }
            }
        }
        .sheet(isPresented: $showNew) {
            NewPlaylistSheet(title: "Nueva lista") { _ = library.createPlaylist(named: $0) }
        }
        .sheet(item: $newSmartList) { SmartListEditor(list: $0) }
    }

    private func bubble(_ d: LibraryDestination, _ title: String, _ icon: String, _ color: Color) -> some View {
        NavigationLink { LibraryDestinationView(destination: d) } label: {
            VStack(spacing: 6) {
                Circle()
                    .fill(LinearGradient(colors: [color, color.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                    .overlay(Image(systemName: icon).font(.title2.weight(.semibold)).foregroundStyle(.white))
                    .frame(width: 64, height: 64)
                    .shadow(color: color.opacity(0.35), radius: 6, y: 3)
                Text(ui: title).font(.caption.weight(.medium)).lineLimit(1).frame(width: 76)
            }
        }
    }

    private func shelf<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ui: title).font(.title2.weight(.heavy)).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) { content() }
                    .padding(.horizontal, 20)
            }
            .blocksTabSwipe()
        }
    }
}

// MARK: - Buscar: "Explorar todo" por géneros (Spotify / Apple Music / Vinilo)

struct BrowseGenresGrid: View {
    @Binding var open: String?
    @Environment(LibraryStore.self) private var library
    @Environment(\.skin) private var skin

    private static let palette: [Color] = [
        Color(red: 0.86, green: 0.15, blue: 0.47), Color(red: 0.12, green: 0.45, blue: 0.85),
        Color(red: 0.55, green: 0.2, blue: 0.85), Color(red: 0.9, green: 0.45, blue: 0.1),
        Color(red: 0.1, green: 0.6, blue: 0.45), Color(red: 0.75, green: 0.1, blue: 0.2),
        Color(red: 0.3, green: 0.3, blue: 0.75), Color(red: 0.55, green: 0.45, blue: 0.1),
    ]

    var body: some View {
        let groups = Array(library.groups(for: .genre).sorted { $0.songs.count > $1.songs.count }.prefix(16))
        if !groups.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    Button { open = g.id } label: {
                        tile(g, color: Self.palette[i % Self.palette.count])
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ g: SongGroup, color: Color) -> some View {
        switch skin {
        case .vinyl:
            HStack(spacing: 10) {
                DiscArt(song: g.coverSong, size: 46)
                Text(verbatim: g.title).font(.subheadline.weight(.bold)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Capsule().fill(color.opacity(0.2)))
        case .appleMusic:
            ZStack(alignment: .bottomLeading) {
                ArtworkView(song: g.coverSong, cornerRadius: 0)
                    .overlay(LinearGradient(colors: [.clear, color.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                Text(verbatim: g.title).font(.headline).foregroundStyle(.white).padding(10)
            }
            .aspectRatio(1.4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        default:
            // Spotify: tarjeta de color con la carátula inclinada en la esquina
            ZStack(alignment: .topLeading) {
                color
                ArtworkView(song: g.coverSong, size: 62, cornerRadius: 3)
                    .rotationEffect(.degrees(25))
                    .shadow(radius: 4)
                    .offset(x: 18, y: 26)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                Text(verbatim: g.title).font(.headline.weight(.bold)).foregroundStyle(.white)
                    .lineLimit(2).padding(10)
            }
            .frame(height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}
