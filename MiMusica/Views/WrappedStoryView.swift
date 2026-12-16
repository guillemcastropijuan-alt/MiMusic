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
/// y al final la tarjeta para guardar o compartir.
struct WrappedStoryView: View {
    let title: String
    let summary: StatsStore.Summary
    @Environment(\.dismiss) private var dismiss
    @Environment(PlayerManager.self) private var player
    @AppStorage("storyMuted") private var muted = false
    @State private var music = StoryMusic()
    /// Si sonaba algo antes de abrir el resumen, se vuelve a poner al cerrarlo
    @State private var wasPlaying = false
    @AppStorage("cardTheme") private var themeRaw = CardTheme.sunset.rawValue

    @State private var index = 0
    @State private var progress: CGFloat = 0
    @State private var paused = false
    @State private var showCards = false

    private let slideDuration: Double = 5.5
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    private enum Slide: Hashable { case intro, minutes, plays, topSong, topSongs, topArtist, topArtists, genre, outro }

    private var slides: [Slide] {
        var s: [Slide] = [.intro, .minutes, .plays]
        if !summary.topSongs.isEmpty { s += [.topSong] }
        if summary.topSongs.count > 1 { s += [.topSongs] }
        if !summary.topArtists.isEmpty { s += [.topArtist] }
        if summary.topArtists.count > 1 { s += [.topArtists] }
        if topGenre != nil { s += [.genre] }
        return s + [.outro]
    }

    /// Una canción distinta para cada pantalla (sin repetir mientras haya canciones)
    private var slideSongs: [Slide: Song] {
        var used = Set<String>()
        var result: [Slide: Song] = [:]
        let ranked = summary.topSongs.map(\.song)
        func take(_ preferred: Song?) -> Song? {
            if let p = preferred, !used.contains(p.id) { used.insert(p.id); return p }
            if let next = ranked.first(where: { !used.contains($0.id) }) { used.insert(next.id); return next }
            return preferred ?? ranked.first
        }
        // Primero las pantallas con canción "propia"
        result[.topSong] = take(ranked.first)
        if let artist = summary.topArtists.first?.name {
            let theirs = ranked.first { $0.artist.localizedCaseInsensitiveContains(artist) && !used.contains($0.id) }
            result[.topArtist] = take(theirs)
        }
        if let genre = topGenre?.name {
            let ofGenre = ranked.first { $0.genre == genre && !used.contains($0.id) }
            result[.genre] = take(ofGenre)
        }
        for s in slides where result[s] == nil {
            result[s] = take(nil)
        }
        return result
    }

    private var theme: CardTheme { CardTheme(rawValue: themeRaw) ?? .sunset }

    /// Género más escuchado (sumando las escuchas de sus canciones)
    private var topGenre: (name: String, plays: Int)? {
        var counts: [String: Int] = [:]
        for item in summary.topSongs {
            guard let g = item.song.genre?.trimmingCharacters(in: .whitespaces), !g.isEmpty else { continue }
            counts[g, default: 0] += item.count
        }
        return counts.max { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    var body: some View {
        let current = slides[min(index, slides.count - 1)]
        ZStack {
            background(for: current)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.6), value: index)

            slide(current)
                .id(index) // cada pantalla vuelve a animarse al entrar
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .opacity))
                .padding(.horizontal, 28)
                .padding(.top, 60)
                .padding(.bottom, 40)

            // Toques: izquierda atrás, derecha adelante; mantener pulsado pausa
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { go(-1) }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { go(1) }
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
            music.play(slideSongs[current])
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
        withAnimation(.spring(duration: 0.5)) { index = next }
        progress = 0
    }

    // MARK: - Partes fijas

    private var progressBars: some View {
        HStack(spacing: 4) {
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
                    .font(.headline)
                    .padding(8)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .padding(8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func background(for slide: Slide) -> some View {
        let colors = theme.colors
        let order: [Slide: (UnitPoint, UnitPoint)] = [
            .intro: (.topLeading, .bottomTrailing), .minutes: (.top, .bottom),
            .plays: (.bottomLeading, .topTrailing), .topSong: (.topTrailing, .bottomLeading),
            .topSongs: (.leading, .trailing), .topArtist: (.bottom, .top),
            .topArtists: (.topLeading, .bottom), .genre: (.trailing, .leading),
            .outro: (.top, .bottomTrailing)
        ]
        let (a, b) = order[slide] ?? (.top, .bottom)
        return ZStack {
            LinearGradient(colors: colors, startPoint: a, endPoint: b)
            Circle().fill(.white.opacity(0.12)).frame(width: 380).blur(radius: 70)
                .offset(x: a == .topLeading ? -120 : 140, y: -260)
            Color.black.opacity(0.18)
        }
    }

    // MARK: - Pantallas

    @ViewBuilder
    private func slide(_ s: Slide) -> some View {
        switch s {
        case .intro:
            VStack(spacing: 18) {
                Spacer()
                Appear(delay: 0.1) {
                    Image(systemName: "music.note").font(.system(size: 80, weight: .bold))
                }
                Appear(delay: 0.5) {
                    Text(verbatim: title.uppercased())
                        .font(.headline.weight(.heavy)).tracking(2).opacity(0.8)
                }
                Appear(delay: 0.9) {
                    Text("Tu música, en resumen")
                        .font(.system(size: 42, weight: .black, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                Spacer()
                Appear(delay: 1.6) {
                    Text("Toca para avanzar").font(.footnote).opacity(0.7)
                }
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
                VStack(spacing: 22) {
                    Spacer()
                    Appear(delay: 0.1) { Text("Tu canción del momento").font(.title3.weight(.bold)).opacity(0.85) }
                    Appear(delay: 0.5, scale: 0.6) {
                        CardArtwork(song: top.song, size: 250)
                            .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                    }
                    Appear(delay: 1.0) {
                        VStack(spacing: 6) {
                            Text(verbatim: top.song.title)
                                .font(.system(size: 30, weight: .black, design: .rounded))
                                .multilineTextAlignment(.center).lineLimit(2)
                            Text(verbatim: top.song.artist).font(.title3).opacity(0.85)
                        }
                    }
                    Appear(delay: 1.5) {
                        Text(verbatim: loc("%lld veces", top.count))
                            .font(.headline.monospacedDigit())
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(.white.opacity(0.2), in: Capsule())
                    }
                    Spacer()
                }
            }
        case .topSongs:
            RankingSlide(title: loc("Canciones más escuchadas"),
                         rows: summary.topSongs.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.song.title, subtitle: $0.song.artist,
                                              trailing: loc("%lld veces", $0.count), song: $0.song, artist: nil)
                         })
        case .topArtist:
            if let top = summary.topArtists.first {
                VStack(spacing: 22) {
                    Spacer()
                    Appear(delay: 0.1) { Text("Tu artista favorito").font(.title3.weight(.bold)).opacity(0.85) }
                    Appear(delay: 0.5, scale: 0.6) {
                        ArtistPhotoCircle(name: top.name, size: 240)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 3))
                            .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                    }
                    Appear(delay: 1.0) {
                        Text(verbatim: top.name)
                            .font(.system(size: 34, weight: .black, design: .rounded))
                            .multilineTextAlignment(.center).lineLimit(2)
                    }
                    Appear(delay: 1.5) {
                        HStack(spacing: 10) {
                            pill("\(top.minutes) min")
                            pill(loc("%lld canciones", top.songs))
                        }
                    }
                    Spacer()
                }
            }
        case .topArtists:
            RankingSlide(title: loc("Artistas más escuchados"),
                         rows: summary.topArtists.prefix(5).map {
                             RankingSlide.Row(id: $0.id, title: $0.name, subtitle: loc("%lld canciones", $0.songs),
                                              trailing: "\($0.minutes) min", song: nil, artist: $0.name)
                         })
        case .genre:
            if let g = topGenre {
                VStack(spacing: 18) {
                    Spacer()
                    Appear(delay: 0.1) { Text("Lo que más suena es").font(.title3.weight(.bold)).opacity(0.85) }
                    Appear(delay: 0.6, scale: 0.5) {
                        Text(verbatim: g.name)
                            .font(.system(size: 56, weight: .black, design: .rounded))
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.5).lineLimit(2)
                    }
                    Appear(delay: 1.2) { pill(loc("%lld veces", g.plays)) }
                    Spacer()
                }
            }
        case .outro:
            VStack(spacing: 20) {
                Appear(delay: 0.1) {
                    Text("Tu resumen").font(.system(size: 30, weight: .black, design: .rounded))
                }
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
                            Button { index = 0; progress = 0 } label: {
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

    private func pill(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.headline.monospacedDigit())
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.white.opacity(0.2), in: Capsule())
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
                .minimumScaleFactor(0.4)
                .lineLimit(1)
            Appear(delay: 0.4) { Text(verbatim: unit).font(.title2.weight(.semibold)) }
            if let footer {
                Appear(delay: 2.0) {
                    Text(verbatim: footer)
                        .font(.headline)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(.white.opacity(0.2), in: Capsule())
                }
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
    let rows: [Row]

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
                            Text(verbatim: row.title).font(.headline).lineLimit(1)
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
