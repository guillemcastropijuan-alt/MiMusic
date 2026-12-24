import Foundation
import Observation
import SwiftUI
import UIKit

struct Song: Identifiable, Codable, Hashable, Sendable {
    /// Ruta relativa dentro de la carpeta Documentos de la app
    let id: String
    var title: String
    var artist: String
    var albumArtist: String?
    var album: String
    var trackNumber: Int?
    var discNumber: Int?
    var year: Int?
    var genre: String?
    var hasLyrics: Bool?
    var duration: Double
    var hasArtwork: Bool
    var fileSize: Int64
    var modified: Double
    var addedAt: Double?
    var metadataVersion: Int?

    var url: URL { Paths.documents.appendingPathComponent(id) }
    /// Archivo .lrc con el mismo nombre que la canción (si existe)
    var lrcURL: URL { url.deletingPathExtension().appendingPathExtension("lrc") }
    /// Clave para agrupar álbumes: mismo nombre y mismo artista de álbum
    var albumKey: String { album.lowercased() + "|" + (albumArtist ?? "").lowercased() }
}

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var songIDs: [String] = []
    /// Orden elegido ("title:asc"…). nil = manual. Las canciones nuevas se colocan en su sitio.
    var sort: String?
}

struct Album: Identifiable {
    let id: String
    let name: String
    let artist: String
    let songs: [Song]

    var coverSong: Song? { songs.first(where: \.hasArtwork) ?? songs.first }
    var year: Int? { songs.compactMap(\.year).min() }
}

/// Un artista con sus canciones y álbumes
struct ArtistEntry: Identifiable, Hashable {
    static func == (a: ArtistEntry, b: ArtistEntry) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    let id: String
    let name: String
    let songs: [Song]
    let albums: [Album]

    var coverSong: Song? { songs.first(where: \.hasArtwork) ?? songs.first }
}

/// Agrupación genérica (género o año)
struct SongGroup: Identifiable {
    let id: String
    let title: String
    let songs: [Song]

    var coverSong: Song? { songs.first(where: \.hasArtwork) ?? songs.first }
}

enum GroupKind {
    case genre, year

    var title: String {
        switch self {
        case .genre: return loc("Géneros")
        case .year: return loc("Por año")
        }
    }
}

/// Una escucha registrada
struct PlayEvent: Sendable {
    let date: Date
    let songID: String
    let seconds: Double
}

/// Pestañas posibles (cuáles se ven y en qué orden se elige en Ajustes › Personalización)
enum AppTab: String, CaseIterable, Identifiable, Codable {
    case queue, nowPlaying, albums, artists, genres, lists, search, settings, home

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .queue: return "list.bullet"
        case .nowPlaying: return "play.circle.fill"
        case .albums: return "square.stack.fill"
        case .artists: return "music.mic"
        case .genres: return "guitars.fill"
        case .lists: return "music.note.list"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape.fill"
        case .home: return "house.fill"
        }
    }

    /// Icono según el diseño (cada uno con los de la app en la que se inspira)
    func icon(for skin: Skin) -> String {
        switch (skin, self) {
        case (.spotify, .home): return "house"
        case (.spotify, .search): return "magnifyingglass"
        case (.spotify, .lists): return "books.vertical"
        case (.appleMusic, .home): return "house.fill"
        case (.appleMusic, .lists): return "square.stack.fill"
        case (.appleMusic, .nowPlaying): return "play.circle.fill"
        default: return icon
        }
    }

    /// Nombre según el diseño
    func title(for skin: Skin) -> String {
        switch (skin, self) {
        case (.spotify, .lists): return loc("Tu biblioteca")
        default: return title
        }
    }

    var title: String {
        switch self {
        case .queue: return loc("Cola")
        case .nowPlaying: return loc("Sonando")
        case .albums: return loc("Álbumes")
        case .artists: return loc("Artistas")
        case .genres: return loc("Géneros")
        case .lists: return loc("Biblioteca")
        case .search: return loc("Buscar")
        case .settings: return loc("Ajustes")
        case .home: return loc("Inicio")
        }
    }
}

/// Pestaña activa, gestos de deslizar y "volver atrás" de cada pestaña
@MainActor
@Observable
final class Router {
    var tab: AppTab = .albums
    /// Pestañas que hay ahora en la barra (las pone la pantalla principal)
    var visibleTabs: [AppTab] = []
    /// Sonando, la cola y Ajustes abiertos por encima (en los diseños que no los
    /// tienen en la barra, como en Spotify o Apple Music)
    var playerSheet = false
    var queueSheet = false
    var settingsSheet = false

    /// Abre Sonando: su pestaña si está en la barra; si no, por encima de todo
    func openNowPlaying() {
        if visibleTabs.contains(.nowPlaying) { tab = .nowPlaying } else { playerSheet = true }
    }

    /// Abre la cola: su pestaña si está en la barra (y no estás en Sonando por encima)
    func openQueue() {
        if visibleTabs.contains(.queue) && !playerSheet { tab = .queue } else { queueSheet = true }
    }

    func openSettings() {
        if visibleTabs.contains(.settings) { tab = .settings } else { settingsSheet = true }
    }
    /// Al cambiar, la pestaña vuelve a su pantalla principal
    var resetTokens: [AppTab: Int] = [:]
    /// Canciones abiertas en el editor de etiquetas
    var tagEditor: SongSelection?
    /// Canción abierta en «Información de canción»
    var songInfo: Song?

    @ObservationIgnored private(set) var previousTab: AppTab = .albums
    /// Cómo volver atrás en cada pestaña (lo registra la pantalla que está encima)
    @ObservationIgnored private var popHandlers: [AppTab: [(id: UUID, pop: () -> Void)]] = [:]
    /// La lista visible de cada pestaña (para saber si está arriba del todo)
    @ObservationIgnored private var scrollViews: [AppTab: WeakScroll] = [:]

    private struct WeakScroll { weak var view: UIScrollView? }

    /// Alto de la barra de búsqueda de abajo en cada pestaña (el mini reproductor se pone encima)
    /// Cada pantalla visible con buscador abajo apunta su alto; manda la última que apareció
    /// (al abrir un álbum desde Álbumes, la de dentro del álbum)
    var bottomBarEntries: [AppTab: [(id: UUID, height: CGFloat)]] = [:]

    func setBottomBar(_ id: UUID, tab: AppTab, height: CGFloat?) {
        var list = bottomBarEntries[tab] ?? []
        if let height {
            if let i = list.firstIndex(where: { $0.id == id }) {
                guard abs(list[i].height - height) > 0.5 else { return }
                list[i].height = height
            } else {
                list.append((id, height))
            }
        } else {
            guard list.contains(where: { $0.id == id }) else { return }
            list.removeAll { $0.id == id }
        }
        bottomBarEntries[tab] = list
    }

    func bottomBarHeight(_ tab: AppTab) -> CGFloat { bottomBarEntries[tab]?.last?.height ?? 0 }

    /// Color para la franja de arriba (hora, batería, cámara) según la pantalla visible
    var topFillEntries: [AppTab: [(id: UUID, key: String, color: Color)]] = [:]

    /// Solo cambia algo si de verdad cambia (si no, se redibujaría sin parar)
    func setTopFill(_ id: UUID, tab: AppTab, key: String, color: Color?) {
        var list = topFillEntries[tab] ?? []
        if let color {
            if let i = list.firstIndex(where: { $0.id == id }) {
                guard list[i].key != key else { return }
                list[i] = (id, key, color)
            } else {
                list.append((id, key, color))
            }
        } else {
            guard list.contains(where: { $0.id == id }) else { return }
            list.removeAll { $0.id == id }
        }
        topFillEntries[tab] = list
    }

    func topFill(_ tab: AppTab) -> Color? { topFillEntries[tab]?.last?.color }

    /// Zonas donde deslizar a los lados NO cambia de apartado (barra de tiempo, ecualizador…),
    /// en coordenadas de pantalla y por pestaña
    @ObservationIgnored private var noSwipeZones: [UUID: (tab: AppTab, rect: CGRect)] = [:]

    func setNoSwipeZone(_ id: UUID, tab: AppTab, rect: CGRect?) {
        noSwipeZones[id] = rect.map { (tab, $0) }
    }

    /// Si ese punto cae sobre un control que se arrastra (con un poco de margen para el dedo)
    func isInNoSwipeZone(_ point: CGPoint) -> Bool {
        noSwipeZones.values.contains { $0.tab == tab && $0.rect.insetBy(dx: -8, dy: -16).contains(point) }
    }

    func setScrollView(_ view: UIScrollView, for tab: AppTab) {
        scrollViews[tab] = WeakScroll(view: view)
    }

    /// Arriba del todo de verdad (mirando el scroll real). Si no se sabe, no.
    /// Mira la lista que hay debajo del dedo (sirve en cualquier pantalla, también las de Ajustes).
    /// Si debajo no hay nada que se desplace, cuenta como arriba.
    func isAtTop(_ tab: AppTab, at point: CGPoint) -> Bool {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        if let window, let hit = window.hitTest(point, with: nil) {
            var v: UIView? = hit
            while let current = v {
                if let scroll = current as? UIScrollView,
                   scroll.contentSize.width <= scroll.bounds.width + 1 {
                    return scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 4
                }
                v = current.superview
            }
            return true
        }
        return isAtTop(tab)
    }

    func isAtTop(_ tab: AppTab) -> Bool {
        guard let scroll = scrollViews[tab]?.view, scroll.window != nil else { return false }
        return scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 4
    }
    /// Mientras arrastras la barra de tiempo u otro control, los gestos de pestaña no cuentan
    @ObservationIgnored var isDraggingControl = false

    /// Toca un icono: si ya estás en esa pestaña, vuelve a su pantalla principal
    func select(_ newTab: AppTab) {
        if newTab == tab {
            resetTokens[newTab, default: 0] += 1
        } else {
            previousTab = tab
            tab = newTab
        }
    }

    /// Pasa a la pestaña de al lado (-1 izquierda, +1 derecha)
    func moveTab(by delta: Int, in all: [AppTab]) {
        guard let i = all.firstIndex(of: tab) else { return }
        let j = i + delta
        guard all.indices.contains(j) else { return }
        select(all[j])
    }

    func goBackTab(visible: [AppTab]) {
        var target = previousTab == tab ? AppTab.albums : previousTab
        if !visible.contains(target) { target = visible.first(where: { $0 != tab }) ?? .settings }
        select(target)
    }

    func registerPop(_ tab: AppTab, id: UUID, pop: @escaping () -> Void) {
        popHandlers[tab, default: []].removeAll { $0.id == id }
        popHandlers[tab, default: []].append((id, pop))
    }

    func unregisterPop(_ tab: AppTab, id: UUID) {
        popHandlers[tab]?.removeAll { $0.id == id }
    }

    /// Vuelve atrás dentro de la pestaña. false si ya estás al principio.
    @discardableResult
    func popTop(_ tab: AppTab) -> Bool {
        guard let handler = popHandlers[tab]?.popLast() else { return false }
        handler.pop()
        return true
    }

    /// Cambiar carátula (de una canción o de un álbum entero)
    var artworkEditor: SongSelection?

    func changeArtwork(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        artworkEditor = SongSelection(songs: songs)
    }

    func editTags(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        // Una canción, gratis; varias a la vez, Plus
        guard songs.count == 1 || PlusStore.shared.require() else { return }
        tagEditor = SongSelection(songs: songs)
    }
}

extension Color {
    /// Color principal de la app (se elige en Personalización)
    static var brand: Color { AccentChoice.current.color }
}

extension Array where Element == Song {
    /// Orden natural para ver un grupo: álbum, nº de pista y título
    func sortedForBrowsing() -> [Song] {
        sorted { a, b in
            if a.album != b.album { return a.album.localizedStandardCompare(b.album) == .orderedAscending }
            return a.isBeforeInAlbum(b)
        }
    }
}

extension Song {
    func isBeforeInAlbum(_ other: Song) -> Bool {
        // Primero por disco (los que no tienen disco cuentan como el 1)
        let d1 = discNumber ?? 1, d2 = other.discNumber ?? 1
        if d1 != d2 { return d1 < d2 }
        switch (trackNumber, other.trackNumber) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: return title.localizedStandardCompare(other.title) == .orderedAscending
        }
    }
}

extension Double {
    /// 125 -> "2:05"   7400 -> "2:03:20"
    var mmss: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let s = Int(self)
        if s >= 3600 {
            return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
