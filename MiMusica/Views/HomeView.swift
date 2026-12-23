import SwiftUI

/// Pestaña Inicio: lo que has escuchado, tus favoritos y lo nuevo, con el aspecto de la
/// pantalla de inicio de la app en la que se inspira cada diseño.
struct HomeView: View {
    @Environment(\.skin) private var skin

    var body: some View {
        switch skin {
        case .spotify: SpotifyHome()
        case .vinyl: VinylHome()
        default: AppleHome()
        }
    }
}

// MARK: - Datos para Inicio

@MainActor
struct HomeData {
    let recentAlbums: [Album]
    let topAlbums: [Album]
    let newAlbums: [Album]
    let topArtists: [ArtistEntry]
    let topSongs: [Song]
    let recentSongs: [Song]

    init(library: LibraryStore, stats: StatsStore) {
        let albums = library.albums
        var albumOf: [String: Album] = [:]
        for a in albums { for s in a.songs { albumOf[s.id] = a } }
        let counts = stats.playCounts()
        let recentIDs = stats.recentlyPlayedIDs(limit: 200)

        var seen = Set<String>()
        recentAlbums = recentIDs.compactMap { albumOf[$0] }.filter { seen.insert($0.id).inserted }.prefix(12).map { $0 }

        topAlbums = albums
            .map { a in (a, a.songs.reduce(0) { $0 + (counts[$1.id] ?? 0) }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(12).map(\.0)

        newAlbums = recentlyAddedAlbums(library, limit: 12)

        let artists = library.artists(albumArtists: true)
        topArtists = artists
            .map { a in (a, a.songs.reduce(0) { $0 + (counts[$1.id] ?? 0) }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .prefix(10).map(\.0)

        let byID = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        topSongs = counts.sorted { $0.value > $1.value }.prefix(20).compactMap { byID[$0.key] }
        recentSongs = recentIDs.prefix(20).compactMap { byID[$0] }
    }
}

private func greeting() -> String {
    let h = Calendar.current.component(.hour, from: Date())
    switch h {
    case 6..<14: return loc("Buenos días")
    case 14..<21: return loc("Buenas tardes")
    default: return loc("Buenas noches")
    }
}

/// Círculo de perfil (abre Ajustes en los diseños que lo llevan ahí)
struct ProfileButton: View {
    var size: CGFloat = 34
    var color: Color = .pink
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.openSettings() } label: {
            Circle().fill(color.gradient)
                .overlay(Image(systemName: "person.fill").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.black.opacity(0.75)))
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Ajustes"))
    }
}

// MARK: - Diseño 1

/// Acceso rápido de Inicio (0 = favoritas, 1 = playlist, 2 = álbum)
private struct QuickTile: Identifiable {
    let id: String
    let title: String
    let kind: Int
    let song: Song?
}

private struct SpotifyHome: View {
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @Environment(PlayerManager.self) private var player
    @State private var chip = 0

    var body: some View {
        let data = HomeData(library: library, stats: stats)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Cabecera: perfil y chips
                HStack(spacing: 8) {
                    ProfileButton(size: 32, color: .orange)
                    ForEach(Array([loc("Todo"), loc("Música"), loc("Álbumes")].enumerated()), id: \.offset) { i, t in
                        Button { withAnimation(.snappy) { chip = i } } label: {
                            Text(verbatim: t)
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(Capsule().fill(chip == i ? Color.green : Color.white.opacity(0.12)))
                                .foregroundStyle(chip == i ? Color.black : Color.white)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .reportsScrollTop()

                // Accesos rápidos: 8 tarjetas en 2 columnas
                quickTiles(data)
                    .padding(.horizontal, 16)

                if chip != 2, !data.recentSongs.isEmpty {
                    section(loc("Escuchado recientemente")) {
                        ForEach(data.recentAlbums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                card(album.coverSong, title: album.name, subtitle: album.artist, size: 130)
                            }
                        }
                    }
                }
                if chip != 2, !data.topArtists.isEmpty {
                    section(loc("Tus artistas favoritos")) {
                        ForEach(data.topArtists) { artist in
                            NavigationLink { ArtistDetailView(artistID: artist.id, albumArtists: true) } label: {
                                VStack(spacing: 8) {
                                    ArtistPhotoView(name: artist.name, fallback: artist.coverSong, size: 140)
                                        .clipShape(Circle())
                                    Text(artist.name).font(.footnote.weight(.semibold)).lineLimit(1)
                                }
                                .frame(width: 140)
                            }
                        }
                    }
                }
                if !data.topAlbums.isEmpty {
                    section(loc("Lo que más pones")) {
                        ForEach(data.topAlbums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                card(album.coverSong, title: album.name, subtitle: loc("Álbum") + " · " + album.artist, size: 150)
                            }
                        }
                    }
                }
                if !data.newAlbums.isEmpty {
                    section(loc("Recién añadidos")) {
                        ForEach(data.newAlbums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                card(album.coverSong, title: album.name, subtitle: album.artist, size: 150)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.45).opacity(0.55), .clear],
                           startPoint: .top, endPoint: .init(x: 0.5, y: 0.35))
                .ignoresSafeArea()
        )
        .toolbar(.hidden, for: .navigationBar)
    }

    private func quickTiles(_ data: HomeData) -> some View {
        // Canciones que te gustan, playlists y lo último que has escuchado
        var tiles: [QuickTile] = [QuickTile(id: "fav", title: loc("Canciones que te gustan"), kind: 0, song: nil)]
        for p in library.playlists.prefix(3) {
            tiles.append(QuickTile(id: p.id, title: p.name, kind: 1, song: library.songs(in: p).first))
        }
        for a in data.recentAlbums where tiles.count < 8 {
            tiles.append(QuickTile(id: a.id, title: a.name, kind: 2, song: a.coverSong))
        }
        for a in library.albums where tiles.count < 8 && !tiles.contains(where: { $0.id == a.id }) {
            tiles.append(QuickTile(id: a.id, title: a.name, kind: 2, song: a.coverSong))
        }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(tiles) { t in
                NavigationLink {
                    switch t.kind {
                    case 0: LibraryDestinationView(destination: .favorites)
                    case 1: PlaylistDetailView(playlistID: t.id)
                    default: AlbumDetailView(albumID: t.id)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Group {
                            if t.kind == 0 {
                                LinearGradient(colors: [Color(red: 0.27, green: 0.17, blue: 0.85), Color(red: 0.55, green: 0.8, blue: 0.78)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
                                    .overlay(Image(systemName: "heart.fill").foregroundStyle(.white))
                            } else if t.kind == 1, let p = library.playlists.first(where: { $0.id == t.id }) {
                                PlaylistCoverView(playlist: p, size: 56)
                            } else {
                                ArtworkView(song: t.song, size: 56, cornerRadius: 0)
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipped()
                        Text(verbatim: t.title)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if let s = t.song, player.current.map({ c in t.kind == 2 && c.album == s.album }) == true {
                            PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(.green).padding(.trailing, 8)
                        }
                    }
                    .background(Color.white.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.title2.weight(.bold)).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) { content() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
            }
            .blocksTabSwipe()
        }
    }

    private func card(_ song: Song?, title: String, subtitle: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(song: song, size: size, cornerRadius: 4)
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(verbatim: subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(width: size, alignment: .leading)
    }
}

// MARK: - Diseño 2 (y Original / Diseño 3 si ponen Inicio)

private struct AppleHome: View {
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @Environment(PlayerManager.self) private var player
    @Environment(AppSettings.self) private var design

    var body: some View {
        let data = HomeData(library: library, stats: stats)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Color.clear.frame(height: 0).reportsScrollTop()
                // Tarjetas grandes "Para ti"
                let picks = Array((data.topAlbums + data.newAlbums + library.albums.shuffledStable()).uniqued().prefix(6))
                if !picks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        title(loc("Para ti"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(Array(picks.enumerated()), id: \.element.id) { i, album in
                                    NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                        bigCard(album, label: i == 0 ? loc("Lo que más escuchas") : i < 3 ? loc("Vuelve a escuchar") : loc("Para descubrir"))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 20)
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.viewAligned)
                        .blocksTabSwipe()
                    }
                }

                if !data.recentAlbums.isEmpty {
                    shelf(loc("Escuchado recientemente")) {
                        ForEach(data.recentAlbums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: { square(album) }
                        }
                    }
                }

                if !data.topSongs.isEmpty {
                    // Canciones más escuchadas en columnas de 4, como en Apple Music
                    VStack(alignment: .leading, spacing: 10) {
                        title(loc("Tus canciones top"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(rows: Array(repeating: GridItem(.fixed(56), spacing: 4), count: 4), spacing: 16) {
                                ForEach(Array(data.topSongs.enumerated()), id: \.element.id) { i, song in
                                    Button { player.play(data.topSongs, startAt: i, from: loc("Tus canciones top")) } label: {
                                        HStack(spacing: 12) {
                                            ArtworkView(song: song, size: 48, cornerRadius: 5)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(song.title).font(.subheadline).lineLimit(1)
                                                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .frame(width: 290)
                                        .overlay(alignment: .bottom) { Divider().padding(.leading, 60) }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        .blocksTabSwipe()
                    }
                }

                if !data.topArtists.isEmpty {
                    shelf(loc("Tus artistas favoritos")) {
                        ForEach(data.topArtists) { artist in
                            NavigationLink { ArtistDetailView(artistID: artist.id, albumArtists: true) } label: {
                                VStack(spacing: 8) {
                                    ArtistPhotoView(name: artist.name, fallback: artist.coverSong, size: 120)
                                        .clipShape(Circle())
                                    Text(artist.name).font(.footnote).lineLimit(1)
                                }
                                .frame(width: 120)
                            }
                        }
                    }
                }

                if !data.newAlbums.isEmpty {
                    shelf(loc("Añadido recientemente")) {
                        ForEach(data.newAlbums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: { square(album) }
                        }
                    }
                }
            }
            .padding(.vertical, 10)
        }
        .navigationTitle("Inicio")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if design.prefs.skin.settingsInProfile {
                ToolbarItem(placement: .topBarTrailing) { ProfileButton(size: 32, color: .pink) }
            }
        }
    }

    private func title(_ t: String) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: t).font(.title2.bold())
            Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
    }

    private func shelf<Content: View>(_ t: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            title(t)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) { content() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
            }
            .blocksTabSwipe()
        }
    }

    private func square(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ArtworkView(song: album.coverSong, size: 160, cornerRadius: 8)
            Text(album.name).font(.footnote).lineLimit(1)
            Text(album.artist).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 160, alignment: .leading)
    }

    private func bigCard(_ album: Album, label: String) -> some View {
        let tint = album.coverSong.map { ArtworkColors.shared.color(for: $0) } ?? .gray
        let w = UIScreen.main.bounds.width * 0.72
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(spacing: 0) {
                ArtworkView(song: album.coverSong, size: w, cornerRadius: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(album.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(album.artist).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(tint.blended(0.75, over: .black))
            }
            .frame(width: w)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 10, y: 5)
        }
    }
}

// MARK: - Diseño 4

private struct VinylHome: View {
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        let data = HomeData(library: library, stats: stats)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text(verbatim: greeting())
                    .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .reportsScrollTop()

                // El tocadiscos: lo que suena (o lo último)
                if let song = player.current ?? data.recentSongs.first {
                    Button { if player.current == nil { player.play([song], startAt: 0, from: loc("Inicio")) } else { router.openNowPlaying() } } label: {
                        HStack(spacing: 18) {
                            SpinningDisc(song: song, size: 130, spinning: player.isPlaying)
                                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: player.current == nil ? loc("Lo último que pusiste") : loc("Sonando ahora"))
                                    .font(.caption.weight(.bold)).foregroundStyle(.tint)
                                Text(song.title).font(.system(.title3, design: .rounded).weight(.bold)).lineLimit(2)
                                Text(song.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }

                discShelf(loc("Escuchado recientemente"), data.recentAlbums)
                discShelf(loc("Lo que más pones"), data.topAlbums)
                discShelf(loc("Recién añadidos"), data.newAlbums)
            }
            .padding(.bottom, 24)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private func discShelf(_ title: String, _ albums: [Album]) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: title).font(.system(.title2, design: .rounded).weight(.heavy)).padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(albums) { album in
                            NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                VStack(spacing: 6) {
                                    DiscArt(song: album.coverSong, size: 124)
                                        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                                    Text(album.name).font(.footnote.weight(.semibold)).lineLimit(1)
                                    Text(album.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 124)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                }
                .blocksTabSwipe()
            }
        }
    }
}

extension Array where Element == Album {
    /// Sin repetir el mismo álbum
    func uniqued() -> [Album] {
        var seen = Set<String>()
        return filter { seen.insert($0.id).inserted }
    }

    /// Mezcla que no cambia en cada redibujado (cambia cada día)
    func shuffledStable() -> [Album] {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        return sorted { ($0.id.hashValue ^ day) < ($1.id.hashValue ^ day) }
    }
}
