import SwiftUI
import AVFoundation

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
    @State private var progress: CGFloat = 0
    @State private var paused = false
    @State private var showCards = false

    private let slideDuration: Double = 6
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    enum Slide: Hashable {
        case intro, minutes, plays, topSong, topSongs
        case artistsIntro, artist(Int), topArtists
        case albums, playlist, genre, outro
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
        if !topAlbums.isEmpty { s.append(.albums) }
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

    /// Top 5 álbumes (sumando las escuchas de sus canciones) con su canción más escuchada
    private var topAlbums: [(name: String, artist: String, plays: Int, best: Song)] {
        var groups: [String: (name: String, artist: String, plays: Int, best: Song, bestCount: Int)] = [:]
        for item in summary.topSongs {
            let s = item.song
            guard s.album != "Álbum desconocido", !library.isSingle(s) else { continue }
            let artist = s.albumArtist ?? s.artist
            let key = s.album.lowercased() + "|" + artist.lowercased()
            if var g = groups[key] {
                g.plays += item.count
                if item.count > g.bestCount { g.best = s; g.bestCount = item.count }
                groups[key] = g
            } else {
                groups[key] = (s.album, artist, item.count, s, item.count)
            }
        }
        return groups.values.sorted { $0.plays > $1.plays }.prefix(5)
            .map { ($0.name, $0.artist, $0.plays, $0.best) }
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
        if let album = topAlbums.first {
            let ofAlbum = ranked.filter { $0.album == album.best.album }
            best([album.best] + ofAlbum, for: .albums)
        }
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
                progressBars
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
            progress += 0.05 / slideDuration
            if progress >= 1 { go(1) }
        }
        .sheet(isPresented: $showCards) {
            ShareCardsSheet(title: title, summary: summary)
        }
    }

    private func go(_ step: Int) {
        let next = index + step
        if next < 0 { progress = 0; return }
        if next >= slides.count { dismiss(); return }
        withAnimation(.spring(duration: 0.55)) { index = next }
        progress = 0
    }

    private func backdropStyle(_ s: Slide) -> StoryBackdrop.Style {
        switch s {
        case .intro, .outro, .artistsIntro: return .blobs
        case .minutes, .plays, .genre: return .rings
        default: return .artwork
        }
    }

    // MARK: - Partes fijas

    private var progressBars: some View {
        HStack(spacing: 3) {
            ForEach(0..<slides.count, id: \.self) { i in
                GeometryReader { g in
                    Capsule().fill(.white.opacity(0.3))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.white)
                                .frame(width: g.size.width * (i < index ? 1 : i == index ? progress : 0))
                        }
                }
                .frame(height: 3)
            }
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.headline).padding(8)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).padding(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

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
                          pills: [loc("%lld veces", top.count)], confetti: true)
            }
        case .topSongs:
            RankingSlide(title: loc("Canciones más escuchadas"), playingID: playingID,
                         rows: summary.topSongs.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.song.title, subtitle: $0.song.artist,
                                              trailing: loc("%lld veces", $0.count), song: $0.song, artist: nil)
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
                        rank: i + 1, artist: a, songs: topSongs(of: a.name), confetti: i == 0)
        case .topArtists:
            RankingSlide(title: loc("Artistas más escuchados"), playingArtist: song?.artist,
                         rows: summary.topArtists.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.name, subtitle: loc("%lld canciones", $0.songs),
                                              trailing: "\($0.minutes) min", song: nil, artist: $0.name)
                         })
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
                          pills: [loc("%lld escuchas", pl.plays), loc("%lld canciones", pl.playlist.songIDs.count)],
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
                    Appear(delay: 1.2) { Pill(text: loc("%lld veces", g.plays)) }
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
                            Button { withAnimation { index = 0 }; progress = 0 } label: {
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

// MARK: - Fondos vivos

/// Fondo animado: la carátula de la canción que suena, difuminada y moviéndose,
/// con manchas de color que flotan (o anillos que laten)
struct StoryBackdrop: View {
    enum Style { case artwork, blobs, rings }
    let song: Song?
    let colors: [Color]
    let style: Style

    var body: some View {
        let art = song.flatMap { UIImage(contentsOfFile: Paths.artworkFile(for: $0.id).path) }
        let base = song.map { ArtworkColors.shared.color(for: $0) } ?? colors.first ?? .purple
        // El fondo nunca puede hacer la pantalla más grande: todo va encima de un
        // rectángulo del tamaño de la pantalla y se recorta a él
        Color.clear.overlay {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                LinearGradient(colors: [base, colors.last ?? .black], startPoint: .top, endPoint: .bottom)
                if let art, style == .artwork {
                    Color.clear.overlay {
                        Image(uiImage: art).resizable().scaledToFill()
                    }
                        .scaleEffect(1.5 + 0.08 * sin(t / 3))
                        .rotationEffect(.degrees(6 * sin(t / 5)))
                        .blur(radius: 45)
                        .opacity(0.85)
                }
                // Manchas de color que flotan
                ForEach(0..<4, id: \.self) { i in
                    let c = i % 2 == 0 ? (colors.first ?? .pink) : base
                    Circle()
                        .fill(c.opacity(style == .artwork ? 0.35 : 0.65))
                        .frame(width: 320, height: 320)
                        .blur(radius: 60)
                        .offset(x: 150 * cos(t / (3 + Double(i)) + Double(i) * 1.7),
                                y: 260 * sin(t / (4 + Double(i)) + Double(i)))
                }
                if style == .rings {
                    ForEach(0..<5, id: \.self) { i in
                        let phase = (t / 2.5 + Double(i) / 5).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .strokeBorder(.white.opacity(0.18 * (1 - phase)), lineWidth: 2)
                            .frame(width: 120 + 700 * phase, height: 120 + 700 * phase)
                    }
                }
                FloatingNotes(time: t)
                // Grano suave y oscurecido abajo para que se lea bien
                LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.05), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        }
        .clipped()
    }
}

/// Notitas que suben despacio por el fondo
private struct FloatingNotes: View {
    let time: TimeInterval
    private let symbols = ["music.note", "music.quarternote.3", "music.note", "music.mic", "headphones", "music.note"]

    var body: some View {
        GeometryReader { g in
            ForEach(0..<8, id: \.self) { i in
                let speed = 0.035 + Double(i % 3) * 0.012
                let p = (time * speed + Double(i) * 0.137).truncatingRemainder(dividingBy: 1)
                let x = g.size.width * (0.08 + 0.84 * ((Double(i) * 0.379).truncatingRemainder(dividingBy: 1)))
                Image(systemName: symbols[i % symbols.count])
                    .font(.system(size: CGFloat(18 + (i % 3) * 10), weight: .bold))
                    .foregroundStyle(.white.opacity(0.18 * sin(p * .pi)))
                    .position(x: x + 20 * sin(time + Double(i)), y: g.size.height * (1.05 - p * 1.1))
                    .rotationEffect(.degrees(15 * sin(time / 2 + Double(i))))
            }
        }
    }
}

/// Anillos que salen hacia fuera detrás de algo
private struct PulseRings: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Color.clear.frame(width: 100, height: 100).overlay {
                ForEach(0..<3, id: \.self) { i in
                    let p = (t / 1.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .strokeBorder(.white.opacity(0.5 * (1 - p)), lineWidth: 3)
                        .frame(width: 100 + 220 * p, height: 100 + 220 * p)
                }
            }
        }
    }
}

/// Carátula que gira un poquito como un vinilo y brilla
private struct SpinningArtwork: View {
    let song: Song
    let size: CGFloat

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            CardArtwork(song: song, size: size)
                .rotation3DEffect(.degrees(8 * sin(t / 1.6)), axis: (x: 0.3, y: 1, z: 0))
                .shadow(color: ArtworkColors.shared.color(for: song).opacity(0.9), radius: 30)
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
    let albums: [(name: String, artist: String, plays: Int, best: Song)]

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
                        Text(verbatim: loc("%lld veces", a.plays))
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

/// Pantalla de cada artista del top: foto, datos y su top 5 de canciones
private struct ArtistSlide: View {
    let kicker: String
    let rank: Int
    let artist: StatsStore.RankedArtist
    let songs: [StatsStore.RankedSong]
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
                        Pill(text: loc("%lld canciones", artist.songs))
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
                                Spacer(minLength: 6)
                                Text(verbatim: loc("%lld veces", item.count))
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
        VStack(alignment: .leading, spacing: 16) {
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
                                Text(verbatim: row.title).font(.headline).lineLimit(1)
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
                }
            }
            Spacer()
        }
    }
}
