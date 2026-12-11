import AppIntents
import Foundation

/// Código compartido entre la app y el widget
enum WidgetShared {
    /// Grupo de apps para compartir datos con el widget
    static let appGroup = "group.com.guillem.mimusica"
    static let widgetKind = "MiMusicaNowPlaying"

    /// Lo que el widget necesita saber de la canción que suena
    struct NowPlaying: Codable {
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var hasArtwork: Bool
    }

    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    static var stateURL: URL? { container?.appendingPathComponent("widget.json") }
    static var artworkURL: URL? { container?.appendingPathComponent("widget-art.jpg") }

    static func read() -> NowPlaying? {
        guard let url = stateURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(NowPlaying.self, from: data)
    }
}

/// Acciones de los botones del widget (se ejecutan dentro de la app)
enum PlaybackAction {
    case toggle, next, previous
}

@MainActor
enum PlaybackBridge {
    static var handler: ((PlaybackAction) -> Void)?
}

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Reproducir o pausar"
    func perform() async throws -> some IntentResult {
        await MainActor.run { PlaybackBridge.handler?(.toggle) }
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Siguiente canción"
    func perform() async throws -> some IntentResult {
        await MainActor.run { PlaybackBridge.handler?(.next) }
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Canción anterior"
    func perform() async throws -> some IntentResult {
        await MainActor.run { PlaybackBridge.handler?(.previous) }
        return .result()
    }
}
