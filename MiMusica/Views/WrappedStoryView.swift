import SwiftUI
import AVFoundation
import CoreImage

/// Música de fondo del resumen: un trozo de una canción distinta en cada pantalla,
/// pasando de una a otra con un fundido (como el Wrapped de Spotify)
@MainActor
final class StoryMusic {
    private var current: AVAudioPlayer?
    private var currentID: String?
    var muted = false {
        didSet { current?.setVolume(muted ? 0 : 1, fadeDuration: 0.4) }
    }

    func play(_ song: Song?) {
        guard let song, song.id != currentID else { return }
        currentID = song.id
        fadeOut(current)
        guard let player = try? AVAudioPlayer(contentsOf: song.url) else { current = nil; return }
        // Empieza hacia el estribillo (más o menos a un tercio) y en bucle por si la pantalla se alarga
        player.currentTime = max(0, player.duration * 0.33)
        player.numberOfLoops = -1
        player.volume = 0
        player.prepareToPlay()
        player.play()
        player.setVolume(muted ? 0 : 1, fadeDuration: 1.0)
        current = player
    }

    func pause() { current?.pause() }
    func resume() { current?.play() }

    func stop() {
        fadeOut(current)
        current = nil
        currentID = nil
    }

    private func fadeOut(_ player: AVAudioPlayer?) {
        guard let player else { return }
        player.setVolume(0, fadeDuration: 0.9)
        Task {
            try? await Task.sleep(for: .seconds(1))
            player.stop()
        }
    }
}

/// Resumen animado tipo "Wrapped": pantallas que pasan solas, una por dato,
/// con música de fondo, fondos vivos con la carátula y al final la tarjeta.
struct WrappedStoryView: View {
    let title: String
    let summary: StatsStore.Summary
    @Environment(\.dismiss) private var dismiss
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @AppStorage("storyMuted") private var muted = false
    @AppStorage("cardTheme") private var themeRaw = CardTheme.sunset.rawValue
    @State private var music = StoryMusic()
    /// Si sonaba algo antes de abrir el resumen, se vuelve a poner al cerrarlo
    @State private var wasPlaying = false

    @State private var index = 0
    /// El avance de la barrita va aparte: así cambiarlo 20 veces por segundo no vuelve a
    /// calcular toda la pantalla (eso era lo que lo dejaba a tirones)
    @State private var clock = StoryClock()
    @State private var paused = false
    @State private var showCards = false

    private let slideDuration: Double = 6
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    enum Slide: Hashable {
        case intro, minutes, plays, topSong, topSongs
        case artistsIntro, artist(Int), topArtists
        case albumsIntro, album(Int), albums, playlist, genre, outro
    }

    private var slides: [Slide] {
        var s: [Slide] = [.intro, .minutes, .plays]
        if !summary.topSongs.isEmpty { s.append(.topSong) }
        if summary.topSongs.count > 1 { s.append(.topSongs) }
        let artists = min(5, summary.topArtists.count)
        if artists > 0 {
            s.append(.artistsIntro)
            // Del 5.º al 1.º, para acabar con el favorito
            for i in stride(from: artists - 1, through: 0, by: -1) { s.append(.artist(i)) }
        }
        if artists > 1 { s.append(.topArtists) }
        let albums = topAlbums.count
        if albums > 0 {
            s.append(.albumsIntro)
            // Del 5.º al 1.º, como con los artistas
            for i in stride(from: albums - 1, through: 0, by: -1) { s.append(.album(i)) }
        }
        if albums > 1 { s.append(.albums) }
        if topPlaylist != nil { s.append(.playlist) }
        if topGenre != nil { s.append(.genre) }
        return s + [.outro]
    }

    private var theme: CardTheme { CardTheme(rawValue: themeRaw) ?? .sunset }

    private var playsBySong: [String: Int] {
        Dictionary(summary.topSongs.map { ($0.song.id, $0.count) }, uniquingKeysWith: +)
    }

    /// Género más escuchado (sumando las escuchas de sus canciones)
    private var topGenre: (name: String, plays: Int)? {
        var counts: [String: Int] = [:]
        for item in summary.topSongs {
            guard let g = item.song.genre?.trimmingCharacters(in: .whitespaces), !g.isEmpty else { continue }
            counts[g, default: 0] += item.count
        }
        return counts.max { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    struct TopAlbum {
        let name: String
        let artist: String
        let plays: Int
        let minutes: Int
        let songs: [StatsStore.RankedSong]   // sus canciones más escuchadas, de más a menos
        var best: Song { songs[0].song }
    }

    /// Top 5 álbumes (sumando las escuchas de sus canciones) con sus canciones más escuchadas
    private var topAlbums: [TopAlbum] {
        var groups: [String: (name: String, artist: String, plays: Int, songs: [StatsStore.RankedSong])] = [:]
        for item in summary.topSongs {
            let s = item.song
            guard s.album != "Álbum desconocido", !library.isSingle(s) else { continue }
            let artist = s.albumArtist ?? s.artist
            let key = s.album.lowercased() + "|" + artist.lowercased()
            groups[key, default: (s.album, artist, 0, [])].plays += item.count
            groups[key]?.songs.append(item)
        }
        return groups.values.sorted { $0.plays > $1.plays }.prefix(5).map { g in
            let songs = g.songs.sorted { $0.count > $1.count }
            let secs = songs.reduce(0.0) { $0 + Double($1.count) * $1.song.duration }
            return TopAlbum(name: g.name, artist: g.artist, plays: g.plays,
                            minutes: Int(secs / 60), songs: Array(songs.prefix(5)))
        }
    }

    /// Tu playlist más escuchada (por las escuchas de sus canciones en este periodo)
    private var topPlaylist: (playlist: Playlist, plays: Int, songs: [Song])? {
        let counts = playsBySong
        let best = library.playlists
            .map { p in (p, p.songIDs.reduce(0) { $0 + (counts[$1] ?? 0) }) }
            .max { $0.1 < $1.1 }
        guard let (p, plays) = best, plays > 0 else { return nil }
        let byID = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let songs = p.songIDs.compactMap { byID[$0] }.sorted { (counts[$0.id] ?? 0) > (counts[$1.id] ?? 0) }
        return (p, plays, songs)
    }

    /// Las 5 canciones más escuchadas de un artista en este periodo
    private func topSongs(of artist: String) -> [RankedSong] {
        let exact = summary.topSongs.filter {
            library.splitArtists($0.song.artist).contains { $0.caseInsensitiveCompare(artist) == .orderedSame }
        }
        let list = exact.isEmpty ? summary.topSongs.filter { $0.song.artist.localizedCaseInsensitiveContains(artist) } : exact
        return Array(list.prefix(5))
    }

    /// Canción más escuchada de un artista en este periodo
    private func topSong(of artist: String) -> RankedSong? {
        summary.topSongs.first { library.splitArtists($0.song.artist).contains { $0.caseInsensitiveCompare(artist) == .orderedSame } }
            ?? summary.topSongs.first { $0.song.artist.localizedCaseInsensitiveContains(artist) }
    }
    typealias RankedSong = StatsStore.RankedSong

    /// Canción de fondo de cada pantalla. Las de "lo más escuchado" (tu nº 1, cada artista,
    /// tu álbum nº 1, tu playlist y tu género) ponen SU más escuchada aunque se repita;
    /// el resto de pantallas cogen canciones que aún no hayan sonado.
    private var slideSongs: [Slide: Song] {
        var used = Set<String>()
        var result: [Slide: Song] = [:]
        let ranked = summary.topSongs.map(\.song)
        /// La primera de la lista que no haya salido; si todas han salido, la primera
        /// La más escuchada de esa categoría, aunque ya haya sonado en otra pantalla
        func best(_ candidates: [Song], for slide: Slide) {
            guard result[slide] == nil, let pick = candidates.first else { return }
            used.insert(pick.id)
            result[slide] = pick
        }
        func take(_ candidates: [Song], for slide: Slide) {
            guard result[slide] == nil else { return }
            if let pick = candidates.first(where: { !used.contains($0.id) }) ?? candidates.first {
                used.insert(pick.id)
                result[slide] = pick
            }
        }
        // 1. Tu canción nº 1 y, en "Canciones más escuchadas", otra de ese top 5
        best(Array(ranked.prefix(1)), for: .topSong)
        take(Array(ranked.dropFirst().prefix(4)), for: .topSongs)
        // 2. Cada artista suena con sus canciones (de su más escuchada hacia abajo)
        for i in 0..<min(5, summary.topArtists.count) {
            best(topSongs(of: summary.topArtists[i].name).map(\.song), for: .artist(i))
        }
        // Las pantallas del top de artistas suenan con canciones de esos artistas
        // (todas juntas y ordenadas por escuchas: siempre las más escuchadas primero)
        let fromTopArtists = summary.topArtists.prefix(5)
            .flatMap { topSongs(of: $0.name) }
            .sorted { $0.count > $1.count }
            .map(\.song)
        take(fromTopArtists, for: .topArtists)
        take(fromTopArtists, for: .artistsIntro)
        // 3. Álbumes: la mejor del nº 1 o, si ya ha salido, otra de ese álbum
        // Cada álbum suena con su canción más escuchada
        let albumList = topAlbums
        for (i, album) in albumList.enumerated() { best(album.songs.map(\.song), for: .album(i)) }
        // La entrada y la lista de álbumes: canciones de esos álbumes, las más escuchadas primero
        let fromTopAlbums = albumList.flatMap(\.songs).sorted { $0.count > $1.count }.map(\.song)
        take(fromTopAlbums, for: .albums)
        take(fromTopAlbums, for: .albumsIntro)
        // 4. Playlist y género
        if let pl = topPlaylist { best(pl.songs, for: .playlist) }
        if let genre = topGenre?.name { best(ranked.filter { $0.genre == genre }, for: .genre) }
        // 5. El resto de pantallas, en orden, con las siguientes de tu ranking
        for slide in slides { take(ranked, for: slide) }
        return result
    }

    var body: some View {
        let current = slides[min(index, slides.count - 1)]
        let songs = slideSongs
        ZStack {
            StoryBackdrop(song: songs[current], colors: theme.colors, style: backdropStyle(current))
                .ignoresSafeArea()
                .id("bg\(index)")
                .transition(.opacity)

            slide(current, song: songs[current])
                .id(index) // cada pantalla vuelve a animarse al entrar
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .scale(scale: 0.92).combined(with: .opacity)))
                .padding(.horizontal, 28)
                .padding(.top, 64)
                .padding(.bottom, 40)

            // Toques: izquierda atrás, derecha adelante; mantener pulsado pausa
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle()).onTapGesture { go(-1) }
                Color.clear.contentShape(Rectangle()).onTapGesture { go(1) }
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.25)
                    .onChanged { _ in paused = true }
                    .onEnded { _ in paused = false }
            )
            .allowsHitTesting(current != .outro)

            VStack {
                StoryProgressBars(clock: clock, count: slides.count, index: index, muted: $muted) { dismiss() }
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden()
        .onAppear {
            wasPlaying = player.isPlaying
            if wasPlaying { player.pause() }
            music.muted = muted
            music.play(songs[current])
        }
        .onChange(of: index) { _, i in
            music.play(slideSongs[slides[min(i, slides.count - 1)]])
        }
        .onChange(of: paused) { _, p in p ? music.pause() : music.resume() }
        .onChange(of: muted) { _, m in music.muted = m }
        .onDisappear {
            music.stop()
            if wasPlaying { player.resume() }
        }
        .onReceive(tick) { _ in
            guard !paused, current != .outro else { return }
            clock.progress += 0.05 / slideDuration
            if clock.progress >= 1 { go(1) }
        }
        .sheet(isPresented: $showCards) {
            ShareCardsSheet(title: title, summary: summary)
        }
    }

    private func go(_ step: Int) {
        let next = index + step
        if next < 0 { clock.progress = 0; return }
        if next >= slides.count { dismiss(); return }
        withAnimation(.spring(duration: 0.55)) { index = next }
        clock.progress = 0
    }

    private func backdropStyle(_ s: Slide) -> StoryBackdrop.Style {
        switch s {
        case .intro, .outro, .artistsIntro, .albumsIntro: return .blobs
        case .minutes, .plays, .genre: return .rings
        default: return .artwork
        }
    }

    // MARK: - Partes fijas

    // MARK: - Pantallas

    @ViewBuilder
    private func slide(_ s: Slide, song: Song?) -> some View {
        let playingID = song?.id
        switch s {
        case .intro:
            VStack(spacing: 18) {
                Spacer()
                Appear(delay: 0.1, scale: 0.3) {
                    ZStack {
                        PulseRings()
                        Image(systemName: "music.note").font(.system(size: 84, weight: .bold))
                            .shadow(color: .white.opacity(0.6), radius: 20)
                    }
                    .frame(height: 220)
                }
                Appear(delay: 0.6) {
                    Text(verbatim: title.uppercased())
                        .font(.headline.weight(.heavy)).tracking(3).opacity(0.85)
                }
                Appear(delay: 1.0) {
                    GlowText(loc("Tu música, en resumen"), size: 44)
                }
                Spacer()
                Appear(delay: 1.8) { Text("Toca para avanzar").font(.footnote).opacity(0.7) }
            }
        case .minutes:
            BigNumberSlide(lead: loc("Has escuchado"), value: summary.minutes,
                           unit: loc("minutos de música"),
                           footer: summary.minutes >= 60 ? loc("Eso son %lld horas.", summary.minutes / 60) : nil)
        case .plays:
            BigNumberSlide(lead: loc("Le has dado al play"), value: summary.plays,
                           unit: loc("veces"),
                           footer: loc("%lld canciones distintas", summary.uniqueSongs))
        case .topSong:
            if let top = summary.topSongs.first {
                HeroSlide(kicker: loc("Tu canción del momento"), rank: 1,
                          image: { SpinningArtwork(song: top.song, size: 250) },
                          title: top.song.title, subtitle: top.song.artist,
                          pills: [timesText(top.count)], confetti: true)
            }
        case .topSongs:
            RankingSlide(title: loc("Canciones más escuchadas"), playingID: playingID,
                         rows: summary.topSongs.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.song.title, subtitle: $0.song.artist,
                                              trailing: timesText($0.count), song: $0.song, artist: nil)
                         })
        case .artistsIntro:
            VStack(spacing: 20) {
                Spacer()
                Appear(delay: 0.1) { Text("Ahora, los artistas").font(.title2.weight(.bold)).opacity(0.9) }
                Appear(delay: 0.6, scale: 0.5) {
                    GlowText(loc("Tu top %lld", min(5, summary.topArtists.count)), size: 64)
                }
                Appear(delay: 1.2) {
                    HStack(spacing: -18) {
                        ForEach(summary.topArtists.prefix(5).reversed(), id: \.id) { a in
                            ArtistPhotoCircle(name: a.name, size: 64)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        }
                    }
                }
                Spacer()
            }
        case .artist(let i):
            let a = summary.topArtists[i]
            ArtistSlide(kicker: i == 0 ? loc("Tu artista favorito") : loc("Tu artista nº %lld", i + 1),
                        rank: i + 1, artist: a, songs: topSongs(of: a.name), playingID: playingID, confetti: i == 0)
        case .topArtists:
            RankingSlide(title: loc("Artistas más escuchados"), playingArtist: song?.artist,
                         rows: summary.topArtists.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.name, subtitle: songsText($0.songs),
                                              trailing: "\($0.minutes) min", song: nil, artist: $0.name)
                         })
        case .albumsIntro:
            let albums = topAlbums
            VStack(spacing: 20) {
                Spacer()
                Appear(delay: 0.1) { Text("Y ahora, los álbumes").font(.title2.weight(.bold)).opacity(0.9) }
                Appear(delay: 0.6, scale: 0.5) {
                    GlowText(loc("Tu top %lld", albums.count), size: 64)
                }
                Appear(delay: 1.2) {
                    // Las carátulas en abanico
                    ZStack {
                        ForEach(Array(albums.enumerated().reversed()), id: \.offset) { i, a in
                            CardArtwork(song: a.best, size: 110)
                                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
                                .rotationEffect(.degrees(Double(i - albums.count / 2) * 9))
                                .offset(x: CGFloat(i - albums.count / 2) * 46, y: CGFloat(abs(i - albums.count / 2)) * 10)
                        }
                    }
                    .frame(height: 160)
                }
                Spacer()
            }
        case .album(let i):
            let a = topAlbums[i]
            AlbumSlide(kicker: i == 0 ? loc("Tu álbum favorito") : loc("Tu álbum nº %lld", i + 1),
                       rank: i + 1, album: a, playingID: playingID, confetti: i == 0)
        case .albums:
            AlbumsSlide(albums: topAlbums)
        case .playlist:
            if let pl = topPlaylist {
                HeroSlide(kicker: loc("Tu playlist más escuchada"), rank: nil,
                          image: {
                              PlaylistCoverView(playlist: pl.playlist, size: 230)
                                  .rotation3DEffect(.degrees(-8), axis: (x: 0, y: 1, z: 0))
                          },
                          title: pl.playlist.name,
                          subtitle: pl.songs.first.map { loc("La que más: %@", $0.title) },
                          pills: [playsText(pl.plays), songsText(pl.playlist.songIDs.count)],
                          confetti: false)
            }
        case .genre:
            if let g = topGenre {
                VStack(spacing: 18) {
                    Spacer()
                    Appear(delay: 0.1) { Text("Lo que más suena es").font(.title3.weight(.bold)).opacity(0.85) }
                    Appear(delay: 0.6, scale: 0.4) {
                        GlowText(g.name, size: 60)
                            .minimumScaleFactor(0.5).lineLimit(2)
                    }
                    Appear(delay: 1.2) { Pill(text: timesText(g.plays)) }
                    Spacer()
                }
            }
        case .outro:
            VStack(spacing: 20) {
                Appear(delay: 0.1) { GlowText(loc("Tu resumen"), size: 32) }
                Appear(delay: 0.4, scale: 0.85) {
                    GeometryReader { g in
                        let scale = min(g.size.width / ShareCard.size.width, g.size.height / ShareCard.size.height)
                        ShareCard(kind: .songs, title: title, summary: summary, theme: theme)
                            .scaleEffect(scale)
                            .frame(width: g.size.width, height: g.size.height)
                            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
                    }
                }
                Appear(delay: 0.8) {
                    VStack(spacing: 10) {
                        Button { showCards = true } label: {
                            Label("Guardar o compartir tarjetas", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(.white, in: Capsule())
                                .foregroundStyle(theme.colors.last ?? .black)
                        }
                        HStack(spacing: 24) {
                            Button { withAnimation { index = 0 }; clock.progress = 0 } label: {
                                Label("Ver otra vez", systemImage: "arrow.counterclockwise")
                            }
                            Button { dismiss() } label: { Label("Cerrar", systemImage: "xmark") }
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
    }
}

// MARK: - Barritas de arriba

@Observable
final class StoryClock {
    var progress: CGFloat = 0
}

struct StoryProgressBars: View {
    let clock: StoryClock
    let count: Int
    let index: Int
    @Binding var muted: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.white.opacity(0.3))
                    .frame(height: 3)
                    .overlay {
                        GeometryReader { g in
                            Capsule().fill(.white)
                                .frame(width: g.size.width * (i < index ? 1 : i == index ? clock.progress : 0))
                                .animation(i == index && clock.progress > 0 ? .linear(duration: 0.05) : nil,
                                           value: clock.progress)
                        }
                    }
            }
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.headline).padding(8)
            }
            Button { onClose() } label: {
                Image(systemName: "xmark").font(.headline).padding(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

// MARK: - Fondos vivos

/// Fondo animado: la carátula de la canción que suena, difuminada y moviéndose despacio,
/// con manchas de color que flotan (o anillos que se abren) y notitas que suben.
/// Todo se mueve con animaciones del sistema (no se redibuja cada fotograma), así va fluido.
struct StoryBackdrop: View {
    enum Style { case artwork, blobs, rings }
    let song: Song?
    let colors: [Color]
    let style: Style
    @State private var drift = false

    var body: some View {
        let base = song.map { ArtworkColors.shared.color(for: $0) } ?? colors.first ?? .purple
        Color.clear.overlay {
            ZStack {
                LinearGradient(colors: [base, colors.last ?? .black], startPoint: .top, endPoint: .bottom)
                if style == .artwork, let song, let art = BlurredArtwork.image(for: song) {
                    Color.clear.overlay {
                        Image(uiImage: art).resizable().scaledToFill()
                    }
                    .scaleEffect(drift ? 1.65 : 1.45)
                    .rotationEffect(.degrees(drift ? 5 : -5))
                    .opacity(0.85)
                }
                // Manchas de color (degradados suaves, sin desenfoque: mucho más ligeras)
                ForEach(0..<3, id: \.self) { i in
                    let c = i % 2 == 0 ? (colors.first ?? .pink) : base
                    Circle()
                        .fill(RadialGradient(colors: [c.opacity(style == .artwork ? 0.45 : 0.8), c.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: 220))
                        .frame(width: 440, height: 440)
                        .offset(x: (drift ? 1 : -1) * CGFloat(120 + i * 30) * (i == 1 ? -1 : 1),
                                y: (drift ? -1 : 1) * CGFloat(180 + i * 60))
                }
                if style == .rings { OpeningRings() }
                FloatingNotes()
                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.05), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 7).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// Carátulas ya difuminadas y pequeñas (se calcula una vez por canción)
@MainActor
enum BlurredArtwork {
    private static var cache: [String: UIImage] = [:]
    private static let context = CIContext()

    static func image(for song: Song) -> UIImage? {
        if let hit = cache[song.id] { return hit }
        guard let source = UIImage(contentsOfFile: Paths.artworkFile(for: song.id).path),
              let input = CIImage(image: source) else { return nil }
        let scale = 160 / max(input.extent.width, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 14).cropped(to: small.extent)
        guard let cg = context.createCGImage(blurred, from: small.extent) else { return nil }
        let image = UIImage(cgImage: cg)
        cache[song.id] = image
        return image
    }
}

/// Anillos que salen del centro y se desvanecen
private struct OpeningRings: View {
    @State private var go = false

    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .strokeBorder(.white.opacity(0.25), lineWidth: 2)
                    .frame(width: 760, height: 760)
                    .scaleEffect(go ? 1 : 0.12)
                    .opacity(go ? 0 : 1)
                    .animation(.easeOut(duration: 4).repeatForever(autoreverses: false).delay(Double(i)), value: go)
            }
        }
        .onAppear { go = true }
    }
}

/// Notitas que suben despacio por el fondo
private struct FloatingNotes: View {
    private let symbols = ["music.note", "music.quarternote.3", "music.note", "headphones", "music.note.list", "music.note"]

    var body: some View {
        GeometryReader { g in
            ForEach(0..<7, id: \.self) { i in
                FloatingNote(symbol: symbols[i % symbols.count],
                             x: g.size.width * (0.1 + 0.8 * ((Double(i) * 0.379).truncatingRemainder(dividingBy: 1))),
                             height: g.size.height,
                             size: CGFloat(18 + (i % 3) * 10),
                             duration: 9 + Double(i % 3) * 3,
                             delay: Double(i) * 1.3)
            }
        }
    }
}

private struct FloatingNote: View {
    let symbol: String
    let x: CGFloat
    let height: CGFloat
    let size: CGFloat
    let duration: Double
    let delay: Double
    @State private var up = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white.opacity(0.16))
            // primero se gira la nota y luego se coloca (así no da vueltas por la pantalla)
            .rotationEffect(.degrees(up ? 14 : -14))
            .position(x: x, y: up ? -40 : height + 40)
            .animation(.linear(duration: duration).repeatForever(autoreverses: false).delay(delay), value: up)
            .onAppear { up = true }
    }
}

/// Anillos que laten detrás de una foto o carátula
private struct PulseRings: View {
    @State private var go = false

    var body: some View {
        Color.clear.frame(width: 100, height: 100).overlay {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .strokeBorder(.white.opacity(0.5), lineWidth: 3)
                    .frame(width: 320, height: 320)
                    .scaleEffect(go ? 1 : 0.32)
                    .opacity(go ? 0 : 1)
                    .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(Double(i) * 0.6), value: go)
            }
        }
        .onAppear { go = true }
    }
}

/// Carátula que se balancea un poco y brilla con su color
private struct SpinningArtwork: View {
    let song: Song
    let size: CGFloat
    @State private var tilt = false

    var body: some View {
        CardArtwork(song: song, size: size)
            .shadow(color: ArtworkColors.shared.color(for: song).opacity(0.9), radius: 26)
            .padding(40)
            .drawingGroup() // la carátula con su brillo se pinta una vez; luego solo se gira
            .padding(-40)
            .rotation3DEffect(.degrees(tilt ? 8 : -8), axis: (x: 0.3, y: 1, z: 0))
            .onAppear {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { tilt = true }
            }
    }
}

/// Texto grande con brillo
private struct GlowText: View {
    let text: String
    let size: CGFloat
    init(_ text: String, size: CGFloat) { self.text = text; self.size = size }

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .black, design: .rounded))
            .multilineTextAlignment(.center)
            .shadow(color: .white.opacity(0.45), radius: 16)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
    }
}

private struct Pill: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.headline.monospacedDigit())
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
    }
}

/// Pantalla de "protagonista": imagen grande, número, nombre y datos
private struct HeroSlide<Img: View>: View {
    let kicker: String
    let rank: Int?
    @ViewBuilder var image: () -> Img
    let title: String
    let subtitle: String?
    let pills: [String]
    let confetti: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 20) {
                Spacer()
                Appear(delay: 0.1) {
                    Text(verbatim: kicker.uppercased())
                        .font(.subheadline.weight(.heavy)).tracking(2).opacity(0.9)
                }
                Appear(delay: 0.45, scale: 0.5) {
                    ZStack(alignment: .topLeading) {
                        ZStack {
                            PulseRings()
                            image()
                                .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                        }
                        if let rank {
                            Text(verbatim: "#\(rank)")
                                .font(.system(size: 34, weight: .black, design: .rounded))
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(.white, in: Capsule())
                                .foregroundStyle(.black)
                                .rotationEffect(.degrees(-8))
                                .offset(x: -6, y: -6)
                        }
                    }
                }
                Appear(delay: 1.0) {
                    VStack(spacing: 6) {
                        GlowText(title, size: 32)
                            .lineLimit(2).minimumScaleFactor(0.6)
                        if let subtitle {
                            Text(verbatim: subtitle).font(.title3).opacity(0.9)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                }
                Appear(delay: 1.5) {
                    HStack(spacing: 10) { ForEach(pills, id: \.self) { Pill(text: $0) } }
                }
                Spacer()
            }
            if confetti { Confetti().allowsHitTesting(false) }
        }
    }
}

/// Top 5 álbumes, cada uno con su mejor canción
private struct AlbumsSlide: View {
    let albums: [WrappedStoryView.TopAlbum]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 4)
            Appear(delay: 0.1) {
                GlowText(loc("Tus álbumes más escuchados"), size: 30)
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            ForEach(Array(albums.enumerated()), id: \.offset) { i, a in
                Appear(delay: 0.5 + Double(i) * 0.35) {
                    HStack(spacing: 12) {
                        Text(verbatim: "\(i + 1)")
                            .font(.system(size: 24, weight: .black, design: .rounded))
                            .frame(width: 26)
                        CardArtwork(song: a.best, size: i == 0 ? 70 : 56)
                            .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: a.name).font(.headline).lineLimit(1)
                            Text(verbatim: a.artist).font(.caption).opacity(0.8).lineLimit(1)
                            HStack(spacing: 4) {
                                Image(systemName: "star.fill").font(.caption2)
                                Text(verbatim: a.best.title).lineLimit(1)
                            }
                            .font(.caption.weight(.semibold))
                            .opacity(0.95)
                        }
                        Spacer(minLength: 6)
                        Text(verbatim: timesText(a.plays))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .fixedSize()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(.ultraThinMaterial.opacity(i == 0 ? 0.9 : 0.6),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Spacer(minLength: 4)
        }
    }
}

/// Pantalla de cada álbum del top: carátula, datos y sus canciones más escuchadas
private struct AlbumSlide: View {
    let kicker: String
    let rank: Int
    let album: WrappedStoryView.TopAlbum
    let playingID: String?
    let confetti: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 14) {
                Spacer(minLength: 4)
                Appear(delay: 0.1) {
                    Text(verbatim: kicker.uppercased())
                        .font(.subheadline.weight(.heavy)).tracking(2).opacity(0.9)
                }
                Appear(delay: 0.4, scale: 0.5) {
                    ZStack(alignment: .topLeading) {
                        ZStack {
                            PulseRings()
                            SpinningArtwork(song: album.best, size: 160)
                        }
                        Text(verbatim: "#\(rank)")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(.white, in: Capsule())
                            .foregroundStyle(.black)
                            .rotationEffect(.degrees(-8))
                            .offset(x: -14, y: -10)
                    }
                }
                Appear(delay: 0.8) {
                    VStack(spacing: 2) {
                        GlowText(album.name, size: 28).lineLimit(1).minimumScaleFactor(0.5)
                        Text(verbatim: album.artist).font(.headline).opacity(0.85).lineLimit(1)
                    }
                }
                Appear(delay: 1.1) {
                    HStack(spacing: 10) {
                        Pill(text: timesText(album.plays))
                        Pill(text: "\(album.minutes) min")
                    }
                }
                VStack(spacing: 8) {
                    ForEach(Array(album.songs.enumerated()), id: \.element.id) { j, item in
                        Appear(delay: 1.6 + Double(j) * 0.3) {
                            HStack(spacing: 12) {
                                Text(verbatim: "\(j + 1)")
                                    .font(.system(size: 18, weight: .black, design: .rounded))
                                    .frame(width: 22)
                                Text(verbatim: item.song.title)
                                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                                if item.song.id == playingID {
                                    Image(systemName: "speaker.wave.2.fill").font(.caption)
                                        .symbolEffect(.variableColor.iterative)
                                }
                                Spacer(minLength: 6)
                                Text(verbatim: timesText(item.count))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .opacity(0.85)
                                    .fixedSize()
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.ultraThinMaterial.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.top, 4)
                Spacer(minLength: 4)
            }
            if confetti { Confetti().allowsHitTesting(false) }
        }
    }
}

/// Pantalla de cada artista del top: foto, datos y su top 5 de canciones
private struct ArtistSlide: View {
    let kicker: String
    let rank: Int
    let artist: StatsStore.RankedArtist
    let songs: [StatsStore.RankedSong]
    let playingID: String?
    let confetti: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 14) {
                Spacer(minLength: 4)
                Appear(delay: 0.1) {
                    Text(verbatim: kicker.uppercased())
                        .font(.subheadline.weight(.heavy)).tracking(2).opacity(0.9)
                }
                Appear(delay: 0.4, scale: 0.5) {
                    ZStack(alignment: .topLeading) {
                        ZStack {
                            PulseRings()
                            ArtistPhotoCircle(name: artist.name, size: 140)
                                .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 3))
                                .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                        }
                        Text(verbatim: "#\(rank)")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(.white, in: Capsule())
                            .foregroundStyle(.black)
                            .rotationEffect(.degrees(-8))
                            .offset(x: -10, y: -6)
                    }
                }
                Appear(delay: 0.8) {
                    GlowText(artist.name, size: 30).lineLimit(1).minimumScaleFactor(0.5)
                }
                Appear(delay: 1.1) {
                    HStack(spacing: 10) {
                        Pill(text: "\(artist.minutes) min")
                        Pill(text: songsText(artist.songs))
                    }
                }
                // Su top 5, fila a fila
                VStack(spacing: 8) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { j, item in
                        Appear(delay: 1.6 + Double(j) * 0.3) {
                            HStack(spacing: 12) {
                                Text(verbatim: "\(j + 1)")
                                    .font(.system(size: 18, weight: .black, design: .rounded))
                                    .frame(width: 22)
                                CardArtwork(song: item.song, size: 40)
                                Text(verbatim: item.song.title)
                                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                                if item.song.id == playingID {
                                    Image(systemName: "speaker.wave.2.fill").font(.caption)
                                        .symbolEffect(.variableColor.iterative)
                                }
                                Spacer(minLength: 6)
                                Text(verbatim: timesText(item.count))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .opacity(0.85)
                                    .fixedSize()
                            }
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.ultraThinMaterial.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.top, 4)
                Spacer(minLength: 4)
            }
            if confetti { Confetti().allowsHitTesting(false) }
        }
    }
}

/// Lluvia de confeti al aparecer el nº 1
private struct Confetti: View {
    @State private var start = Date()
    private let pieces: [(x: Double, speed: Double, spin: Double, color: Color, delay: Double)] = (0..<70).map { _ in
        (Double.random(in: 0...1), Double.random(in: 0.35...0.7), Double.random(in: -6...6),
         [Color.yellow, .pink, .white, .mint, .orange, .cyan].randomElement()!, Double.random(in: 0.7...1.4))
    }

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, size in
                for p in pieces {
                    let lt = t - p.delay
                    guard lt > 0, lt < 4 else { continue }
                    let y = -20 + lt * p.speed * size.height
                    let x = p.x * size.width + 18 * sin(lt * 3 + p.spin)
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(lt * p.spin))
                    c.opacity = max(0, 1 - lt / 4)
                    c.fill(Path(CGRect(x: -4, y: -7, width: 8, height: 14)), with: .color(p.color))
                }
            }
        }
    }
}

// MARK: - Piezas animadas

/// Aparece con un poco de retraso, subiendo y (si se pide) creciendo
private struct Appear<Content: View>: View {
    let delay: Double
    var scale: CGFloat = 1
    @ViewBuilder var content: Content
    @State private var shown = false

    var body: some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 24)
            .scaleEffect(shown ? 1 : scale)
            .onAppear {
                withAnimation(.spring(duration: 0.7, bounce: 0.3).delay(delay)) { shown = true }
            }
    }
}

/// Un número grande que cuenta desde 0
private struct BigNumberSlide: View {
    let lead: String
    let value: Int
    let unit: String
    let footer: String?
    @State private var shown: Double = 0

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Appear(delay: 0.1) { Text(verbatim: lead).font(.title2.weight(.bold)).opacity(0.9) }
            Text(verbatim: "\(Int(shown))")
                .font(.system(size: 92, weight: .black, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: shown))
                .shadow(color: .white.opacity(0.5), radius: 20)
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Appear(delay: 0.4) { Text(verbatim: unit).font(.title2.weight(.semibold)) }
            if let footer {
                Appear(delay: 2.0) { Pill(text: footer) }
            }
            Spacer()
        }
        .task {
            // Cuenta hacia arriba en ~1,6 s
            let steps = 40
            for i in 1...steps {
                try? await Task.sleep(for: .milliseconds(40))
                let t = Double(i) / Double(steps)
                let eased = 1 - pow(1 - t, 3)
                withAnimation(.linear(duration: 0.04)) { shown = Double(value) * eased }
            }
        }
    }
}

/// Lista del 1 al 5 que va apareciendo fila a fila
private struct RankingSlide: View {
    struct Row: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let trailing: String
        let song: Song?
        let artist: String?
    }

    let title: String
    var playingID: String? = nil
    /// Intérprete de la canción que suena (para marcar su artista en la lista)
    var playingArtist: String? = nil
    let rows: [Row]

    private func isPlaying(_ row: Row) -> Bool {
        if let id = playingID, row.song?.id == id { return true }
        if let who = playingArtist, let name = row.artist,
           who.localizedCaseInsensitiveContains(name) { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer()
            Appear(delay: 0.1) {
                Text(verbatim: title)
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                Appear(delay: 0.5 + Double(i) * 0.35) {
                    HStack(spacing: 14) {
                        Text(verbatim: "\(i + 1)")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .frame(width: 30)
                        if let song = row.song {
                            CardArtwork(song: song, size: 54)
                        } else if let artist = row.artist {
                            ArtistPhotoCircle(name: artist, size: 54)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(verbatim: row.title).font(.headline).lineLimit(2).minimumScaleFactor(0.75)
                                // La que está sonando de fondo
                                if isPlaying(row) {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.caption)
                                        .symbolEffect(.variableColor.iterative)
                                }
                            }
                            Text(verbatim: row.subtitle).font(.subheadline).opacity(0.8).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(verbatim: row.trailing)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .fixedSize()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    // Con fondo, para que las notas que flotan detrás no pisen los números
                    .background(.ultraThinMaterial.opacity(i == 0 ? 0.9 : 0.6),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Spacer()
        }
    }
}
