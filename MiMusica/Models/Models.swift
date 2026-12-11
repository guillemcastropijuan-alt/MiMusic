import Foundation

struct Song: Identifiable, Codable, Hashable, Sendable {
    /// Ruta relativa dentro de la carpeta Documentos de la app
    let id: String
    var title: String
    var artist: String
    var album: String
    var trackNumber: Int?
    var year: Int?
    var genre: String?
    var hasLyrics: Bool?
    var duration: Double
    var hasArtwork: Bool
    var fileSize: Int64
    var modified: Double
    var metadataVersion: Int?

    var url: URL { Paths.documents.appendingPathComponent(id) }
    /// Archivo .lrc con el mismo nombre que la canción (si existe)
    var lrcURL: URL { url.deletingPathExtension().appendingPathExtension("lrc") }
}

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var songIDs: [String] = []
}

struct Album: Identifiable {
    var id: String { name }
    let name: String
    let artist: String
    let songs: [Song]

    var coverSong: Song? { songs.first(where: \.hasArtwork) ?? songs.first }
}

/// Agrupación genérica (artista, género o año)
struct SongGroup: Identifiable {
    let id: String
    let title: String
    let songs: [Song]

    var coverSong: Song? { songs.first(where: \.hasArtwork) ?? songs.first }
}

enum GroupKind {
    case artist, genre, year

    var title: String {
        switch self {
        case .artist: return "Artistas"
        case .genre: return "Géneros"
        case .year: return "Años"
        }
    }
}

/// Una escucha registrada
struct PlayEvent: Sendable {
    let date: Date
    let songID: String
    let seconds: Double
}

extension Array where Element == Song {
    /// Orden natural para ver un grupo: álbum, nº de pista y título
    func sortedForBrowsing() -> [Song] {
        sorted { a, b in
            if a.album != b.album { return a.album.localizedStandardCompare(b.album) == .orderedAscending }
            switch (a.trackNumber, b.trackNumber) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
        }
    }
}

extension Double {
    /// 125 -> "2:05"
    var mmss: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let s = Int(self)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
