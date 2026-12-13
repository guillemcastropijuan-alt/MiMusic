import Foundation

/// Formas de ordenar una lista de canciones (botón Ordenar de las playlists)
enum SongSort: String, CaseIterable, Identifiable {
    case title, album, artist, albumArtist, genre, duration, year, modified, added, lastPlayed, plays

    var id: String { rawValue }

    var name: String {
        switch self {
        case .title: return loc("Título")
        case .album: return loc("Álbum")
        case .artist: return loc("Artista")
        case .albumArtist: return loc("Artista del álbum")
        case .genre: return loc("Género")
        case .duration: return loc("Duración")
        case .year: return loc("Año")
        case .modified: return loc("Fecha de modificación")
        case .added: return loc("Fecha en que se agregó")
        case .lastPlayed: return loc("Última reproducción")
        case .plays: return loc("Reproducciones")
        }
    }

    var icon: String {
        switch self {
        case .title: return "textformat"
        case .album: return "square.stack"
        case .artist: return "music.mic"
        case .albumArtist: return "person.crop.square"
        case .genre: return "guitars"
        case .duration: return "clock"
        case .year: return "calendar"
        case .modified: return "pencil.and.list.clipboard"
        case .added: return "plus.circle"
        case .lastPlayed: return "clock.arrow.circlepath"
        case .plays: return "flame"
        }
    }

    /// Textos de las dos direcciones
    var ascendingName: String {
        switch self {
        case .plays: return loc("Menos reproducidas primero")
        case .duration: return loc("Más cortas primero")
        case .year, .modified, .added, .lastPlayed: return loc("Más antiguas primero")
        default: return loc("A → Z")
        }
    }

    var descendingName: String {
        switch self {
        case .plays: return loc("Más reproducidas primero")
        case .duration: return loc("Más largas primero")
        case .year, .modified, .added, .lastPlayed: return loc("Más recientes primero")
        default: return loc("Z → A")
        }
    }

    func sorted(_ songs: [Song], ascending: Bool,
                playCounts: [String: Int], lastPlayed: [String: Date]) -> [Song] {
        func text(_ s: Song) -> String {
            switch self {
            case .title: return s.title
            case .album: return s.album
            case .artist: return s.artist
            case .albumArtist: return s.albumArtist ?? s.artist
            case .genre: return s.genre ?? ""
            default: return ""
            }
        }
        func number(_ s: Song) -> Double {
            switch self {
            case .duration: return s.duration
            case .year: return Double(s.year ?? 0)
            case .modified: return s.modified
            case .added: return s.addedAt ?? s.modified
            case .lastPlayed: return lastPlayed[s.id]?.timeIntervalSince1970 ?? 0
            case .plays: return Double(playCounts[s.id] ?? 0)
            default: return 0
            }
        }
        let isText = [.title, .album, .artist, .albumArtist, .genre].contains(self)
        return songs.enumerated().sorted { a, b in
            if isText {
                let r = text(a.element).localizedStandardCompare(text(b.element))
                if r != .orderedSame { return ascending ? r == .orderedAscending : r == .orderedDescending }
            } else {
                let x = number(a.element), y = number(b.element)
                if x != y { return ascending ? x < y : x > y }
            }
            // Empate: dentro del mismo álbum, por disco y pista; si no, el orden que tenían
            if self == .album || self == .albumArtist {
                let da = (a.element.discNumber ?? 1, a.element.trackNumber ?? 0)
                let db = (b.element.discNumber ?? 1, b.element.trackNumber ?? 0)
                if da != db { return da < db }
            }
            return a.offset < b.offset
        }
        .map(\.element)
    }
}
