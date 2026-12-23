import SwiftUI

/// Diseño completo de la interfaz. No es solo el color: cambia la barra de pestañas,
/// el mini reproductor, la pantalla de Sonando, las filas de canciones, la cuadrícula
/// de álbumes y la letra de toda la app.
enum Skin: String, Codable, CaseIterable, Identifiable {
    case original, spotify, appleMusic, musicolet, vinyl

    var id: String { rawValue }

    var name: String {
        switch self {
        case .original: return loc("Original")
        case .spotify: return loc("Diseño %lld", 1)
        case .appleMusic: return loc("Diseño %lld", 2)
        case .musicolet: return loc("Diseño %lld", 3)
        case .vinyl: return loc("Diseño %lld", 4)
        }
    }

    /// Ajustes va en el círculo de perfil de arriba (como en esas apps), no en la barra
    var settingsInProfile: Bool { self == .spotify || self == .appleMusic }

    /// Pestañas de cada diseño, como en la app en la que se inspira. Sonando y la cola,
    /// si no están en la barra, se abren por encima al tocar el mini reproductor.
    var tabLayout: (order: [AppTab], visible: [AppTab])? {
        switch self {
        case .original: return nil
        case .spotify: return ([.home, .search, .lists], [.home, .search, .lists])
        case .appleMusic: return ([.home, .lists, .search], [.home, .lists, .search])
        case .musicolet: return ([.queue, .albums, .artists, .genres, .lists, .search, .settings],
                                 [.queue, .albums, .artists, .genres, .lists, .search])
        case .vinyl: return ([.home, .nowPlaying, .albums, .lists, .search, .settings],
                             [.home, .nowPlaying, .albums, .lists, .search])
        }
    }

    // MARK: Barra de pestañas

    enum TabBarStyle { case bar, floating, textUnderline, dots, spotify }

    var tabBar: TabBarStyle {
        switch self {
        case .original: return .bar
        case .spotify: return .spotify
        case .appleMusic: return .floating
        case .musicolet: return .textUnderline
        case .vinyl: return .dots
        }
    }

    // MARK: Mini reproductor

    enum MiniStyle { case card, spotify, pill, flat, round }

    var mini: MiniStyle {
        switch self {
        case .original: return .card
        case .spotify: return .spotify
        case .appleMusic: return .pill
        case .musicolet: return .flat
        case .vinyl: return .round
        }
    }

    // MARK: Filas y carátulas

    var rowArtwork: CGFloat {
        switch self {
        case .musicolet: return 40
        case .appleMusic: return 46
        case .vinyl: return 46
        default: return 48
        }
    }

    var rowCorner: CGFloat {
        switch self {
        case .spotify: return 3
        case .appleMusic: return 6
        case .musicolet: return 4
        case .vinyl: return 999
        case .original: return 8
        }
    }

    var circularArtwork: Bool { self == .vinyl }

    /// Qué sale a la derecha de cada canción
    enum RowTrailing { case duration, more, none }
    var rowTrailing: RowTrailing {
        switch self {
        case .original, .musicolet: return .duration
        case .spotify, .appleMusic: return .more
        case .vinyl: return .none
        }
    }

    /// Debajo del título: "artista · álbum" o solo el artista
    var rowShowsAlbum: Bool { self == .original || self == .musicolet }

    var albumCorner: CGFloat {
        switch self {
        case .original: return 10
        case .spotify: return 4
        case .appleMusic: return 8
        case .musicolet: return 2
        case .vinyl: return 999
        }
    }

    var albumShadow: Bool { self == .original || self == .appleMusic }

    var fontDesign: Font.Design {
        switch self {
        case .vinyl: return .rounded
        default: return .default
        }
    }

    /// Los títulos de las filas, más marcados en Spotify
    var rowTitleWeight: Font.Weight {
        switch self {
        case .spotify: return .semibold
        default: return .regular
        }
    }
}

private struct SkinKey: EnvironmentKey {
    static let defaultValue: Skin = .original
}

extension EnvironmentValues {
    var skin: Skin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}

/// Lista lisa (Musicolet) o agrupada (el resto)
struct PlainOrGroupedList: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View {
        if plain { content.listStyle(.plain) } else { content.listStyle(.insetGrouped) }
    }
}
