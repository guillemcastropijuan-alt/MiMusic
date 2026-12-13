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

    @ViewBuilder
    private func card(_ index: Int) -> some View {
        cardContent(index)
            .frame(width: ShareCard.size.width, height: ShareCard.size.height)
            .scaleEffect(0.9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Text(verbatim: title.uppercased())
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white.opacity(0.75))
            Text(verbatim: kind == .songs ? loc("Mis canciones más escuchadas") : loc("Mis artistas más escuchados"))
                .font(.system(size: 25, weight: .black))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 4)
                .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 7) {
                if kind == .songs {
                    ForEach(Array(summary.topSongs.prefix(10).enumerated()), id: \.element.id) { i, item in
                        HStack(spacing: 9) {
                            rank(i)
                            CardArtwork(song: item.song, size: 34)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.song.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                                Text(item.song.artist).font(.system(size: 11)).opacity(0.75).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(verbatim: loc("%lld veces", item.count))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .opacity(0.85)
                        }
                    }
                } else {
                    ForEach(Array(summary.topArtists.prefix(10).enumerated()), id: \.element.id) { i, artist in
                        HStack(spacing: 9) {
                            rank(i)
                            ArtistPhotoCircle(name: artist.name, size: 34)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(artist.name).font(.system(size: 13, weight: .bold)).lineLimit(1)
                                Text(verbatim: loc("%lld canciones", artist.songs)).font(.system(size: 11)).opacity(0.75)
                            }
                            Spacer(minLength: 4)
                            Text(verbatim: "\(artist.minutes) min")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .opacity(0.85)
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "\(summary.minutes)").font(.system(size: 26, weight: .black).monospacedDigit())
                    Text("minutos escuchados").font(.system(size: 11, weight: .semibold)).opacity(0.75)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "music.note")
                    Text(verbatim: "Mi Música")
                }
                .font(.system(size: 12, weight: .heavy))
                .opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(theme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func rank(_ i: Int) -> some View {
        Text(verbatim: "\(i + 1)")
            .font(.system(size: i < 3 ? 18 : 14, weight: .black).monospacedDigit())
            .frame(width: 22)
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
