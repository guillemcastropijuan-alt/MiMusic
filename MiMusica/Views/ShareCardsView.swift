import SwiftUI
import UIKit

/// Colores para las tarjetas
enum CardTheme: String, CaseIterable, Identifiable {
    case sunset, ocean, fire, forest, night, gold, candy

    var id: String { rawValue }

    var colors: [Color] {
        switch self {
        case .sunset: return [.pink, .purple, .indigo]
        case .ocean: return [Color(red: 0.0, green: 0.75, blue: 0.85), .blue, Color(red: 0.12, green: 0.1, blue: 0.45)]
        case .fire: return [.yellow, .orange, .red]
        case .forest: return [Color(red: 0.55, green: 0.85, blue: 0.35), Color(red: 0.1, green: 0.55, blue: 0.4), Color(red: 0.05, green: 0.25, blue: 0.25)]
        case .night: return [Color(white: 0.25), Color(white: 0.1), .black]
        case .gold: return [Color(red: 1, green: 0.85, blue: 0.4), Color(red: 0.85, green: 0.55, blue: 0.15), Color(red: 0.45, green: 0.25, blue: 0.05)]
        case .candy: return [Color(red: 1, green: 0.55, blue: 0.75), Color(red: 0.6, green: 0.5, blue: 1), Color(red: 0.35, green: 0.8, blue: 1)]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Hoja con las dos tarjetas (canciones y artistas), para elegir colores y guardarlas como foto
struct ShareCardsSheet: View {
    let title: String
    let summary: StatsStore.Summary
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardTheme") private var themeRaw = CardTheme.sunset.rawValue
    @State private var page = 0
    @State private var savedMessage: String?

    private var theme: CardTheme { CardTheme(rawValue: themeRaw) ?? .sunset }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TabView(selection: $page) {
                    card(0).tag(0)
                    card(1).tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                // Colores
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(CardTheme.allCases) { t in
                            Button { themeRaw = t.rawValue } label: {
                                Circle()
                                    .fill(t.gradient)
                                    .frame(width: 38, height: 38)
                                    .overlay {
                                        if t == theme {
                                            Circle().strokeBorder(Color.primary, lineWidth: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }

                HStack(spacing: 12) {
                    Button {
                        save()
                    } label: {
                        Label("Guardar en Fotos", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    if let image = render(page) {
                        ShareLink(item: Image(uiImage: image),
                                  preview: SharePreview(loc("Mis más escuchadas"), image: Image(uiImage: image))) {
                            Label("Compartir", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("Tarjetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .overlay(alignment: .top) {
                if let savedMessage {
                    Text(verbatim: savedMessage)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .padding(.top, 6)
                }
            }
        }
    }

    /// La tarjeta a escala para que quepa entera en la hoja
    private func card(_ index: Int) -> some View {
        GeometryReader { g in
            let scale = min((g.size.width - 40) / ShareCard.size.width,
                            (g.size.height - 40) / ShareCard.size.height, 1.2)
            cardContent(index)
                .scaleEffect(scale)
                .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
                .frame(width: g.size.width, height: g.size.height)
        }
    }

    private func cardContent(_ index: Int) -> some View {
        ShareCard(kind: index == 0 ? .songs : .artists, title: title, summary: summary, theme: theme)
    }

    private func render(_ index: Int) -> UIImage? {
        let renderer = ImageRenderer(content: cardContent(index))
        renderer.scale = 3
        return renderer.uiImage
    }

    private func save() {
        guard let image = render(page) else { return }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        withAnimation { savedMessage = loc("Guardada en Fotos") }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { savedMessage = nil }
        }
    }
}

/// La tarjeta en sí (9:16, como una historia de Instagram)
struct ShareCard: View {
    enum Kind { case songs, artists }
    static let size = CGSize(width: 340, height: 604)

    let kind: Kind
    let title: String
    let summary: StatsStore.Summary
    let theme: CardTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            featured.padding(.top, 12)
            list.padding(.top, 14)
            Spacer(minLength: 0)
            footer
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    // MARK: Partes

    private var background: some View {
        ZStack {
            theme.gradient
            // Manchas de luz difuminadas para dar profundidad
            Circle()
                .fill(.white.opacity(0.22))
                .frame(width: 260, height: 260)
                .blur(radius: 60)
                .offset(x: 120, y: -230)
            Circle()
                .fill((theme.colors.first ?? .white).opacity(0.55))
                .frame(width: 300, height: 300)
                .blur(radius: 70)
                .offset(x: -140, y: 260)
            // Algo más oscuro abajo, para que se lea bien el texto con cualquier color
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "music.note")
                Text(verbatim: "MY MUSIC")
            }
            .font(.system(size: 10, weight: .heavy))
            .tracking(1.2)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white.opacity(0.18), in: Capsule())

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: kind == .songs ? loc("Canciones más escuchadas") : loc("Artistas más escuchados"))
                    .font(.system(size: 25, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                Text(verbatim: title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .opacity(0.8)
            }
        }
    }

    /// El nº 1 en grande
    @ViewBuilder
    private var featured: some View {
        if kind == .songs, let top = summary.topSongs.first {
            HStack(spacing: 14) {
                CardArtwork(song: top.song, size: 64)
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                    .overlay(alignment: .topLeading) { crown }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: top.song.title)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(verbatim: top.song.artist)
                        .font(.system(size: 13, weight: .medium))
                        .opacity(0.8)
                        .lineLimit(1)
                    Text(verbatim: timesText(top.count))
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.22), in: Capsule())
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else if kind == .artists, let top = summary.topArtists.first {
            HStack(spacing: 14) {
                ArtistPhotoCircle(name: top.name, size: 64)
                    .overlay { Circle().strokeBorder(.white.opacity(0.6), lineWidth: 2) }
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                    .overlay(alignment: .topLeading) { crown }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: top.name)
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(verbatim: songsText(top.songs))
                        .font(.system(size: 13, weight: .medium))
                        .opacity(0.8)
                    Text(verbatim: "\(top.minutes) min")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.22), in: Capsule())
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private var crown: some View {
        Text(verbatim: "1")
            .font(.system(size: 15, weight: .black, design: .rounded))
            .foregroundStyle(theme.colors.last ?? .black)
            .frame(width: 28, height: 28)
            .background(Circle().fill(.white))
            .offset(x: -8, y: -8)
    }

    /// Del 2 al 10
    private var list: some View {
        VStack(alignment: .leading, spacing: 5) {
            if kind == .songs {
                ForEach(Array(summary.topSongs.prefix(10).enumerated()).dropFirst(), id: \.element.id) { i, item in
                    row(rank: i + 1) {
                        CardArtwork(song: item.song, size: 30)
                    } title: {
                        item.song.title
                    } subtitle: {
                        item.song.artist
                    } trailing: {
                        timesText(item.count)
                    }
                }
            } else {
                ForEach(Array(summary.topArtists.prefix(10).enumerated()).dropFirst(), id: \.element.id) { i, artist in
                    row(rank: i + 1) {
                        ArtistPhotoCircle(name: artist.name, size: 30)
                    } title: {
                        artist.name
                    } subtitle: {
                        songsText(artist.songs)
                    } trailing: {
                        "\(artist.minutes) min"
                    }
                }
            }
        }
    }

    private func row<Art: View>(rank: Int,
                                @ViewBuilder art: () -> Art,
                                title: () -> String,
                                subtitle: () -> String,
                                trailing: () -> String) -> some View {
        HStack(spacing: 9) {
            Text(verbatim: "\(rank)")
                .font(.system(size: 14, weight: .black, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 24, alignment: .center)
                .opacity(0.9)
            art()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title()).font(.system(size: 12.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                Text(verbatim: subtitle()).font(.system(size: 10.5)).opacity(0.72).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(verbatim: trailing())
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .opacity(0.85)
        }
        .frame(height: 31)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            stat(value: "\(summary.minutes)", label: loc("minutos"))
            stat(value: "\(summary.plays)", label: loc("escuchas"))
            stat(value: "\(summary.uniqueSongs)", label: loc("canciones"))
        }
    }

    private func stat(value: String, label: String) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: value).font(.system(size: 17, weight: .black, design: .rounded).monospacedDigit())
            Text(verbatim: label).font(.system(size: 9.5, weight: .semibold)).opacity(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Carátula leída del disco al momento (para que salga también al guardar la tarjeta como foto)
struct CardArtwork: View {
    let song: Song
    let size: CGFloat

    var body: some View {
        Group {
            if let image = UIImage(contentsOfFile: Paths.artworkFile(for: song.id).path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.2)
                    Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
    }
}

/// Foto del artista (o su inicial) en un círculo, sin esperas
struct ArtistPhotoCircle: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if let image = ArtistPhotoStore.shared.image(for: name) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.gray.opacity(0.6), .gray.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    Text(verbatim: String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}
