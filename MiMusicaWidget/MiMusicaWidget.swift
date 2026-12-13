import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let state: WidgetShared.NowPlaying?
    let artwork: UIImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(),
                        state: .init(title: "Canción", artist: "Artista", album: "Álbum",
                                     isPlaying: false, hasArtwork: false),
                        artwork: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        // La app avisa al widget cada vez que cambia la canción o se pausa
        completion(Timeline(entries: [current()], policy: .never))
    }

    private func current() -> NowPlayingEntry {
        let state = WidgetShared.read()
        var artwork: UIImage?
        if state?.hasArtwork == true, let url = WidgetShared.artworkURL {
            artwork = UIImage(contentsOfFile: url.path)
        }
        return NowPlayingEntry(date: Date(), state: state, artwork: artwork)
    }
}

struct NowPlayingWidgetView: View {
    let entry: NowPlayingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let state = entry.state {
                switch family {
                case .systemSmall: small(state)
                case .systemLarge: large(state)
                case .accessoryRectangular: lockRectangular(state)
                case .accessoryCircular: lockCircular(state)
                case .accessoryInline: Text("♪ \(state.title) · \(state.artist)")
                default: medium(state)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "music.note").font(.title)
                    if WidgetShared.container == nil {
                        // Para saber por qué no llegan los datos
                        Text(verbatim: "Sin acceso a los datos de la app")
                            .font(.caption2).multilineTextAlignment(.center)
                        Text(verbatim: WidgetShared.appGroup)
                            .font(.system(size: 8)).multilineTextAlignment(.center)
                    } else {
                        Text("Abre Mi Música").font(.caption)
                        Text(verbatim: WidgetShared.appGroup).font(.system(size: 8))
                    }
                }
                .foregroundStyle(.secondary)
                .padding(4)
            }
        }
        .containerBackground(for: .widget) {
            if isLockScreen {
                Color.clear
            } else {
            ZStack {
                Color.black
                if let art = entry.artwork {
                    Image(uiImage: art).resizable().scaledToFill().blur(radius: 30).opacity(0.55)
                }
            }
            }
        }
    }

    private var isLockScreen: Bool {
        family == .accessoryRectangular || family == .accessoryCircular || family == .accessoryInline
    }

    // MARK: Pantalla de bloqueo

    private func lockRectangular(_ state: WidgetShared.NowPlaying) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(state.title).font(.headline).lineLimit(1)
                Text(state.artist).font(.caption).lineLimit(1).opacity(0.8)
            }
            Spacer(minLength: 0)
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.title3)
            }
            .buttonStyle(.plain)
        }
    }

    private func lockCircular(_ state: WidgetShared.NowPlaying) -> some View {
        Button(intent: TogglePlaybackIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.title2)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Grande

    private func large(_ state: WidgetShared.NowPlaying) -> some View {
        VStack(spacing: 12) {
            artworkView(size: 190)
                .shadow(radius: 10)
            VStack(spacing: 3) {
                Text(state.title).font(.headline).lineLimit(1)
                Text(state.artist).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Text(state.album).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            controls(state).font(.title2)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func artworkView(size: CGFloat) -> some View {
        Group {
            if let art = entry.artwork {
                Image(uiImage: art).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func controls(_ state: WidgetShared.NowPlaying) -> some View {
        HStack(spacing: 18) {
            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill")
            }
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.title3)
            }
            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func small(_ state: WidgetShared.NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            artworkView(size: 52)
            Spacer(minLength: 0)
            Text(state.title).font(.caption.bold()).lineLimit(1)
            Text(state.artist).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            controls(state)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ state: WidgetShared.NowPlaying) -> some View {
        HStack(spacing: 14) {
            artworkView(size: 110)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.title).font(.headline).lineLimit(2)
                Text(state.artist).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Text(state.album).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Spacer(minLength: 0)
                controls(state)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
    }
}

struct MiMusicaNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.widgetKind, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Mi Música")
        .description("La canción que suena, con sus controles.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main
struct MiMusicaWidgetBundle: WidgetBundle {
    var body: some Widget {
        MiMusicaNowPlayingWidget()
    }
}
