import Foundation
import Observation

struct Song: Identifiable, Codable, Hashable, Sendable {
    /// Ruta relativa dentro de la carpeta Documentos de la app
    let id: String
    var title: String
    var artist: String
    var albumArtist: String?
    var album: String
    var trackNumber: Int?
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
struct ArtistEntry: Identifiable {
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
        case .genre: return "Géneros"
        case .year: return "Por año"
        }
    }
}

/// Una escucha registrada
struct PlayEvent: Sendable {
    let date: Date
    let songID: String
    let seconds: Double
}

/// Pestañas de la barra superior
enum AppTab: String, CaseIterable, Identifiable {
    case queue, nowPlaying, albums, artists, genres, lists, search, settings

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .queue: return "list.bullet.indent"
        case .nowPlaying: return "play.circle.fill"
        case .albums: return "opticaldisc"
        case .artists: return "person.fill"
        case .genres: return "tag.fill"
        case .lists: return "music.note.list"
        case .search: return "magnifyingglass"
        case .settings: return "ellipsis"
        }
    }

    var title: String {
        switch self {
        case .queue: return "Cola"
        case .nowPlaying: return "Reproduciendo"
        case .albums: return "Álbumes"
        case .artists: return "Artistas"
        case .genres: return "Géneros"
        case .lists: return "Listas"
        case .search: return "Buscar"
        case .settings: return "Ajustes"
        }
    }
}

/// Pestaña activa (para poder saltar de una a otra desde cualquier pantalla)
@MainActor
@Observable
final class Router {
    var tab: AppTab = .albums
    /// Al cambiar, la pestaña vuelve a su pantalla principal
    var resetTokens: [AppTab: Int] = [:]

    /// Toca un icono: si ya estás en esa pestaña, vuelve a su pantalla principal
    func select(_ newTab: AppTab) {
        if newTab == tab {
            resetTokens[newTab, default: 0] += 1
        } else {
            tab = newTab
        }
    }
    /// Canciones abiertas en el editor de etiquetas
    var tagEditor: SongSelection?

    func editTags(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        tagEditor = SongSelection(songs: songs)
    }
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
