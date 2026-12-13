import AppIntents
import Foundation

/// Código compartido entre la app y el widget
enum WidgetShared {
    /// Grupo de apps para compartir datos con el widget
    /// Al instalar con Sideloadly el grupo se cambia de nombre: se lee del perfil que lleva la app
    /// (embedded.mobileprovision) y, si no hay, se usa el nuestro.
    static let appGroup: String = {
        let fallback = "group.com.guillem.mimusica"
        var bundleURL = Bundle.main.bundleURL
        // El widget vive dentro de la app (PlugIns/…appex): se mira primero el suyo y luego el de la app
        var candidates = [bundleURL.appendingPathComponent("embedded.mobileprovision")]
        if bundleURL.pathExtension == "appex" {
            bundleURL = bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            candidates.append(bundleURL.appendingPathComponent("embedded.mobileprovision"))
        }
        for url in candidates {
            guard let data = try? Data(contentsOf: url),
                  let start = data.range(of: Data("<?xml".utf8)),
                  let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
            else { continue }
            let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
            guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                  let ents = plist["Entitlements"] as? [String: Any],
                  let groups = ents["com.apple.security.application-groups"] as? [String],
                  !groups.isEmpty
            else { continue }
            return groups.first { $0.lowercased().contains("mimusica") } ?? groups[0]
        }
        return fallback
    }()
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
