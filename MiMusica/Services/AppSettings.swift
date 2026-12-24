import Observation
import SwiftUI

/// Color principal de la app
enum AccentChoice: String, CaseIterable, Identifiable, Codable {
    case rojo, coral, naranja, amarillo, lima, verde, menta, turquesa, cian, azul, indigo, morado, lavanda, rosa, fucsia, marron, grafito

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .rojo: return Color(red: 0.98, green: 0.18, blue: 0.33)
        case .rosa: return Color(red: 1.0, green: 0.38, blue: 0.68)
        case .morado: return Color(red: 0.62, green: 0.36, blue: 0.96)
        case .azul: return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .verde: return Color(red: 0.2, green: 0.78, blue: 0.4)
        case .naranja: return Color(red: 1.0, green: 0.55, blue: 0.1)
        case .coral: return Color(red: 1.0, green: 0.45, blue: 0.4)
        case .amarillo: return Color(red: 1.0, green: 0.78, blue: 0.0)
        case .lima: return Color(red: 0.6, green: 0.85, blue: 0.1)
        case .menta: return Color(red: 0.2, green: 0.85, blue: 0.65)
        case .turquesa: return Color(red: 0.1, green: 0.75, blue: 0.75)
        case .cian: return Color(red: 0.2, green: 0.75, blue: 1.0)
        case .indigo: return Color(red: 0.35, green: 0.35, blue: 0.95)
        case .lavanda: return Color(red: 0.72, green: 0.6, blue: 1.0)
        case .fucsia: return Color(red: 0.95, green: 0.2, blue: 0.85)
        case .marron: return Color(red: 0.72, green: 0.5, blue: 0.32)
        case .grafito: return Color(red: 0.6, green: 0.62, blue: 0.66)
        }
    }

    var name: String {
        switch self {
        case .rojo: return loc("Rojo")
        case .rosa: return loc("Rosa")
        case .morado: return loc("Morado")
        case .azul: return loc("Azul")
        case .verde: return loc("Verde")
        case .naranja: return loc("Naranja")
        case .coral: return loc("Coral")
        case .amarillo: return loc("Amarillo")
        case .lima: return loc("Lima")
        case .menta: return loc("Menta")
        case .turquesa: return loc("Turquesa")
        case .cian: return loc("Cian")
        case .indigo: return loc("Índigo")
        case .lavanda: return loc("Lavanda")
        case .fucsia: return loc("Fucsia")
        case .marron: return loc("Marrón")
        case .grafito: return loc("Grafito")
        }
    }

    /// El elegido (se lee directamente para que Color.brand siempre esté al día)
    static var current: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accentChoice") ?? "") ?? .rojo
    }
}

/// Qué pasa al tocar la carátula en Sonando
enum ArtworkTapAction: String, Codable, CaseIterable, Identifiable {
    case nothing, lyrics, artwork, playPause
    var id: String { rawValue }
    var name: String {
        switch self {
        case .nothing: return loc("No hacer nada")
        case .lyrics: return loc("Mostrar la letra")
        case .artwork: return loc("Ver la carátula en grande")
        case .playPause: return loc("Pausar / reanudar")
        }
    }
}

/// Sitios con buscador propio; en cada uno eliges si la barra va arriba o abajo
enum SearchPlace: String, CaseIterable, Identifiable {
    case albums, albumDetail, artists, queue, songLists, groups, allSongs
    var id: String { rawValue }
    var name: String {
        switch self {
        case .albums: return loc("Todos los álbumes")
        case .albumDetail: return loc("Dentro de un álbum")
        case .artists: return loc("Artistas")
        case .queue: return loc("Cola")
        case .songLists: return loc("Listas y playlists")
        case .groups: return loc("Géneros y años")
        case .allSongs: return loc("Todas las canciones")
        }
    }
    /// Como Musicolet: arriba en las cuadrículas, abajo en las listas de canciones
    var defaultBottom: Bool {
        switch self {
        case .queue, .albumDetail, .songLists, .allSongs: return true
        default: return false
        }
    }
}

/// Entradas de Biblioteca › Explorar
enum LibraryItem: String, CaseIterable, Identifiable {
    case albums, artists, genres, years, singles
    var id: String { rawValue }
    var name: String {
        switch self {
        case .albums: return loc("Álbumes")
        case .artists: return loc("Artistas")
        case .genres: return loc("Géneros")
        case .years: return loc("Por año")
        case .singles: return loc("Singles")
        }
    }
    /// La pestaña de la barra que lleva a lo mismo (si la hay)
    var tab: AppTab? {
        switch self {
        case .albums: return .albums
        case .artists: return .artists
        case .genres: return .genres
        default: return nil
        }
    }
}

/// Posición de la letra
enum LyricsAlign: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing
    var id: String { rawValue }
}

/// Preferencias de diseño y gestos (Ajustes › Personalización)
struct DesignPrefs: Codable, Equatable {
    /// Todas las pestañas en el orden elegido
    var tabOrder: [AppTab] = [.queue, .nowPlaying, .albums, .artists, .genres, .lists, .search, .settings, .home]
    /// Pestañas ocultas
    var hiddenTabs: [AppTab] = [.artists, .genres, .home]
    var tabBarAtTop = false
    var showTabLabels = true
    var swipeChangesTab = true
    var swipeLeftGoesBack = true
    var swipeDownGoesBack = true
    var showMiniPlayer = true
    var tintedPlayer = true
    var tapArtworkForLyrics = true
    var albumColumns = 3
    var largeTitles = true
    /// "system", "dark" o "light"
    var colorMode = "system"
    /// Color del fondo de toda la app (nil = el normal)
    var backgroundTint: String?
    var artworkTap: ArtworkTapAction = .lyrics
    /// Letra: 0 pequeña, 1 normal, 2 grande
    var lyricsSize = 1
    var lyricsAlign: LyricsAlign = .leading
    var lyricsSerif = false
    /// Barra de búsqueda abajo (true) o arriba (false), por sitio
    var searchBottom: [String: Bool] = [:]
    /// Sitios donde no quieres buscador
    var searchHidden: [String] = []
    /// Casilla de Singles en Álbumes y si va al principio o al final
    var singlesInAlbums = true
    var singlesAtEnd = false
    /// Apartados que NO salen en Biblioteca › Explorar (por defecto salen todos)
    var libraryHidden: [String] = []
    /// Diseño de toda la interfaz (barra, reproductor, filas, cuadrícula…)
    var skin: Skin = .original

    init() {}

    func showsInLibrary(_ item: LibraryItem) -> Bool { !libraryHidden.contains(item.rawValue) }

    /// Ni en la barra ni en Biblioteca (ni casilla en Álbumes, para Singles): no se puede entrar
    func isUnreachable(_ item: LibraryItem) -> Bool {
        guard !showsInLibrary(item) else { return false }
        if let tab = item.tab { return hiddenTabs.contains(tab) }
        if item == .singles { return !singlesInAlbums || hiddenTabs.contains(.albums) }
        return true
    }

    func searchShown(_ place: SearchPlace) -> Bool { !searchHidden.contains(place.rawValue) }

    func searchAtBottom(_ place: SearchPlace) -> Bool {
        searchBottom[place.rawValue] ?? place.defaultBottom
    }

    // Lee con valores por defecto lo que falte (para versiones futuras)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DesignPrefs()
        tabOrder = (try? c.decode([AppTab].self, forKey: .tabOrder)) ?? d.tabOrder
        hiddenTabs = (try? c.decode([AppTab].self, forKey: .hiddenTabs)) ?? d.hiddenTabs
        tabBarAtTop = (try? c.decode(Bool.self, forKey: .tabBarAtTop)) ?? d.tabBarAtTop
        showTabLabels = (try? c.decode(Bool.self, forKey: .showTabLabels)) ?? d.showTabLabels
        swipeChangesTab = (try? c.decode(Bool.self, forKey: .swipeChangesTab)) ?? d.swipeChangesTab
        swipeLeftGoesBack = (try? c.decode(Bool.self, forKey: .swipeLeftGoesBack)) ?? d.swipeLeftGoesBack
        swipeDownGoesBack = (try? c.decode(Bool.self, forKey: .swipeDownGoesBack)) ?? d.swipeDownGoesBack
        showMiniPlayer = (try? c.decode(Bool.self, forKey: .showMiniPlayer)) ?? d.showMiniPlayer
        tintedPlayer = (try? c.decode(Bool.self, forKey: .tintedPlayer)) ?? d.tintedPlayer
        tapArtworkForLyrics = (try? c.decode(Bool.self, forKey: .tapArtworkForLyrics)) ?? d.tapArtworkForLyrics
        albumColumns = (try? c.decode(Int.self, forKey: .albumColumns)) ?? d.albumColumns
        largeTitles = (try? c.decode(Bool.self, forKey: .largeTitles)) ?? d.largeTitles
        colorMode = (try? c.decode(String.self, forKey: .colorMode)) ?? d.colorMode
        backgroundTint = try? c.decode(String.self, forKey: .backgroundTint)
        artworkTap = (try? c.decode(ArtworkTapAction.self, forKey: .artworkTap))
            ?? (tapArtworkForLyrics ? .lyrics : .nothing)
        lyricsSize = (try? c.decode(Int.self, forKey: .lyricsSize)) ?? d.lyricsSize
        lyricsAlign = (try? c.decode(LyricsAlign.self, forKey: .lyricsAlign)) ?? d.lyricsAlign
        lyricsSerif = (try? c.decode(Bool.self, forKey: .lyricsSerif)) ?? d.lyricsSerif
        searchBottom = (try? c.decode([String: Bool].self, forKey: .searchBottom)) ?? d.searchBottom
        searchHidden = (try? c.decode([String].self, forKey: .searchHidden)) ?? d.searchHidden
        singlesInAlbums = (try? c.decode(Bool.self, forKey: .singlesInAlbums)) ?? d.singlesInAlbums
        singlesAtEnd = (try? c.decode(Bool.self, forKey: .singlesAtEnd)) ?? d.singlesAtEnd
        libraryHidden = (try? c.decode([String].self, forKey: .libraryHidden)) ?? d.libraryHidden
        skin = (try? c.decode(Skin.self, forKey: .skin)) ?? d.skin
        // Si aparece una pestaña nueva en una versión futura, se añade al final
        for tab in AppTab.allCases where !tabOrder.contains(tab) {
            tabOrder.append(tab)
            // Inicio llegó más tarde: a quien ya tenía la app no le aparece de golpe
            if tab == .home && !hiddenTabs.contains(.home) { hiddenTabs.append(.home) }
        }
    }

    /// Pestañas que se ven, en orden. Ajustes siempre está: en la barra o, en los
    /// diseños que lo llevan en tu perfil (el círculo de arriba), ahí.
    var visibleTabs: [AppTab] {
        tabOrder.filter { tab in
            if tab == .settings { return !skin.settingsInProfile }
            return !hiddenTabs.contains(tab)
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    private(set) var prefs: DesignPrefs
    private(set) var accent: AccentChoice = AccentChoice.current

    init() {
        if let data = UserDefaults.standard.data(forKey: "designPrefs"),
           let saved = try? JSONDecoder().decode(DesignPrefs.self, from: data) {
            prefs = saved
        } else {
            prefs = DesignPrefs()
        }
    }

    func update(_ change: (inout DesignPrefs) -> Void) {
        var p = prefs
        change(&p)
        guard p != prefs else { return }
        prefs = p
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: "designPrefs")
        }
    }

    func binding<T>(_ keyPath: WritableKeyPath<DesignPrefs, T>) -> Binding<T> {
        Binding(get: { self.prefs[keyPath: keyPath] },
                set: { value in self.update { $0[keyPath: keyPath] = value } })
    }

    func setAccent(_ choice: AccentChoice) {
        UserDefaults.standard.set(choice.rawValue, forKey: "accentChoice")
        accent = choice
    }

    func setTab(_ tab: AppTab, visible: Bool) {
        guard tab != .settings else { return }
        update { p in
            p.hiddenTabs.removeAll { $0 == tab }
            if !visible { p.hiddenTabs.append(tab) }
        }
    }

    func setLibrary(_ item: LibraryItem, visible: Bool) {
        update { p in
            p.libraryHidden.removeAll { $0 == item.rawValue }
            if !visible { p.libraryHidden.append(item.rawValue) }
        }
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        update { $0.tabOrder.move(fromOffsets: source, toOffset: destination) }
    }

    /// Al perder o recuperar Plus: el diseño de pago se guarda y vuelve tal cual
    func plusChanged(_ on: Bool) {
        struct Backup: Codable { var prefs: DesignPrefs; var accent: String }
        let d = UserDefaults.standard, key = "plusDesignBackup"
        if on {
            guard let data = d.data(forKey: key),
                  let b = try? JSONDecoder().decode(Backup.self, from: data) else { return }
            d.removeObject(forKey: key)
            AppBackground.setSkin(b.prefs.skin)
            AppBackground.apply(b.prefs.backgroundTint.flatMap(AccentChoice.init(rawValue:)))
            update { $0 = b.prefs }
            setAccent(AccentChoice(rawValue: b.accent) ?? .rojo)
        } else if prefs.skin != .original || prefs.backgroundTint != nil {
            if let data = try? JSONEncoder().encode(Backup(prefs: prefs, accent: accent.rawValue)) {
                d.set(data, forKey: key)
            }
            let changesSkin = prefs.skin != .original
            AppBackground.setSkin(.original)
            AppBackground.apply(nil)
            update { p in
                if changesSkin { Skin.original.apply(to: &p) }
                p.backgroundTint = nil
            }
            if changesSkin { setAccent(Skin.original.accent) }
        }
    }

    func reset() {
        update { $0 = DesignPrefs() }
        setAccent(.rojo)
    }
}
