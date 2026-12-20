import Foundation

/// Cómo se ordena la cuadrícula de Álbumes
enum AlbumSort: String, CaseIterable, Identifiable {
    case name, artist, year, added, plays, lastPlayed, songs

    var id: String { rawValue }

    var name: String {
        switch self {
        case .name: return loc("Nombre")
        case .artist: return loc("Artista")
        case .year: return loc("Año")
        case .added: return loc("Fecha en que se agregó")
        case .plays: return loc("Reproducciones")
        case .lastPlayed: return loc("Última reproducción")
        case .songs: return loc("Número de canciones")
        }
    }

    var icon: String {
        switch self {
        case .name: return "textformat"
        case .artist: return "music.mic"
        case .year: return "calendar"
        case .added: return "plus.circle"
        case .plays: return "play.circle"
        case .lastPlayed: return "clock.arrow.circlepath"
        case .songs: return "number"
        }
    }

    var isText: Bool { self == .name || self == .artist }

    /// Lo normal para cada uno: A→Z, o lo más nuevo / más escuchado primero
    var defaultAscending: Bool { isText }

    func sorted(_ albums: [Album], ascending: Bool,
                playCounts: [String: Int], lastPlayed: [String: Date]) -> [Album] {
        func number(_ a: Album) -> Double {
            switch self {
            case .year: return Double(a.year ?? 0)
            case .added: return a.songs.map { $0.addedAt ?? $0.modified }.max() ?? 0
            case .plays: return Double(a.songs.reduce(0) { $0 + (playCounts[$1.id] ?? 0) })
            case .lastPlayed: return a.songs.compactMap { lastPlayed[$0.id]?.timeIntervalSince1970 }.max() ?? 0
            case .songs: return Double(a.songs.count)
            default: return 0
            }
        }
        // Se calcula una vez por álbum (no en cada comparación)
        let keyed: [(Album, Double, String)] = albums.map { a in
            (a, isText ? 0 : number(a), self == .artist ? a.artist : a.name)
        }
        return keyed.enumerated().sorted { x, y in
            let a = x.element, b = y.element
            if isText {
                let r = a.2.localizedStandardCompare(b.2)
                if r != .orderedSame { return ascending ? r == .orderedAscending : r == .orderedDescending }
                // Mismo artista: por año y luego por nombre
                if self == .artist {
                    let ya = a.0.year ?? 0, yb = b.0.year ?? 0
                    if ya != yb { return ya < yb }
                    let r2 = a.0.name.localizedStandardCompare(b.0.name)
                    if r2 != .orderedSame { return r2 == .orderedAscending }
                }
            } else if a.1 != b.1 {
                return ascending ? a.1 < b.1 : a.1 > b.1
            }
            return x.offset < y.offset
        }
        .map(\.element.0)
    }
}
