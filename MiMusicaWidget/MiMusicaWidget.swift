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
                default: medium(state)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "music.note").font(.title)
                    Text("Abre Mi Música").font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Color.black
                if let art = entry.artwork {
                    Image(uiImage: art).resizable().scaledToFill().blur(radius: 30).opacity(0.55)
                }
            }
        }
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
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MiMusicaWidgetBundle: WidgetBundle {
    var body: some Widget {
        MiMusicaNowPlayingWidget()
    }
}
