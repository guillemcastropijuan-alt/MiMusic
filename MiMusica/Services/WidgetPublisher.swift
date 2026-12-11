import UIKit
import WidgetKit

/// Pasa al widget la canción que suena (solo cuando cambia algo)
@MainActor
enum WidgetPublisher {
    private static var lastKey = ""

    static func publish(song: Song?, isPlaying: Bool) {
        let key = "\(song?.id ?? "-")|\(isPlaying)"
        guard key != lastKey, let stateURL = WidgetShared.stateURL else { return }
        let songChanged = lastKey.split(separator: "|").first.map(String.init) != (song?.id ?? "-")
        lastKey = key

        guard let song else {
            try? FileManager.default.removeItem(at: stateURL)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.widgetKind)
            return
        }

        var hasArtwork = false
        if let artURL = WidgetShared.artworkURL {
            if songChanged {
                try? FileManager.default.removeItem(at: artURL)
                if let image = ArtworkCache.shared.image(for: song),
                   let data = image.preparingThumbnail(of: CGSize(width: 300, height: 300))?.jpegData(compressionQuality: 0.8)
                    ?? image.jpegData(compressionQuality: 0.7) {
                    hasArtwork = (try? data.write(to: artURL, options: .atomic)) != nil
                }
            } else {
                hasArtwork = FileManager.default.fileExists(atPath: artURL.path)
            }
        }

        let state = WidgetShared.NowPlaying(title: song.title, artist: song.artist, album: song.album,
                                            isPlaying: isPlaying, hasArtwork: hasArtwork)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.widgetKind)
    }
}
