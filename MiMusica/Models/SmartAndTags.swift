import Foundation

// MARK: - Editor de etiquetas

/// Campos que se pueden corregir dentro de la app
enum TagField: String, CaseIterable, Identifiable, Codable {
    case title, artist, albumArtist, album, discNumber, trackNumber, year, genre

    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: return loc("Título")
        case .artist: return loc("Artista")
        case .albumArtist: return loc("Artista del álbum")
        case .album: return loc("Álbum")
        case .discNumber: return loc("Nº de disco")
        case .trackNumber: return loc("Nº de pista")
        case .year: return loc("Año")
        case .genre: return loc("Género")
        }
    }

    var isNumber: Bool { self == .trackNumber || self == .discNumber || self == .year }

    func value(of song: Song) -> String {
        switch self {
        case .title: return song.title
        case .artist: return song.artist
        case .albumArtist: return song.albumArtist ?? ""
        case .album: return song.album
        case .discNumber: return song.discNumber.map { "\($0)" } ?? ""
        case .trackNumber: return song.trackNumber.map { "\($0)" } ?? ""
        case .year: return song.year.map { "\($0)" } ?? ""
        case .genre: return song.genre ?? ""
        }
    }
}

/// Correcciones guardadas para una canción (lo que no está puesto se lee del archivo)
struct TagOverride: Codable, Equatable {
    var values: [String: String] = [:]

    var isEmpty: Bool { values.isEmpty }

    subscript(field: TagField) -> String? {
        get { values[field.rawValue] }
        set { values[field.rawValue] = newValue }
    }

    func apply(to song: Song) -> Song {
        var s = song
        for field in TagField.allCases {
            guard let v = self[field] else { continue }
            switch field {
            case .title: s.title = v
            case .artist: s.artist = v
            case .albumArtist: s.albumArtist = v
            case .album: s.album = v
            case .discNumber: s.discNumber = Int(v)
            case .trackNumber: s.trackNumber = Int(v)
            case .year: s.year = Int(v)
            case .genre: s.genre = v
            }
        }
        return s
    }
}

/// Para abrir el editor de etiquetas desde cualquier pantalla
struct SongSelection: Identifiable {
    let id = UUID()
    let songs: [Song]
}

// MARK: - Listas inteligentes

enum SmartField: String, Codable, CaseIterable, Identifiable {
    case title, artist, albumArtist, album, genre, year, plays, addedDays, playedDays, favorite, minutes

    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: return loc("Título")
        case .artist: return loc("Artista")
        case .albumArtist: return loc("Artista del álbum")
        case .album: return loc("Álbum")
        case .genre: return loc("Género")
        case .year: return loc("Año")
        case .plays: return loc("Escuchas")
        case .addedDays: return loc("Añadida hace (días)")
        case .playedDays: return loc("Escuchada hace (días)")
        case .favorite: return loc("Favorita")
        case .minutes: return loc("Duración (min)")
        }
    }

    var isNumeric: Bool {
        switch self {
        case .year, .plays, .addedDays, .playedDays, .minutes: return true
        default: return false
        }
    }

    var needsValue: Bool { self != .favorite }

    var operators: [SmartOp] {
        if self == .favorite { return [.is, .isNot] }
        return isNumeric ? [.less, .greater, .is, .isNot] : [.contains, .notContains, .is, .isNot]
    }
}

enum SmartOp: String, Codable, CaseIterable, Identifiable {
    case contains, notContains, `is`, isNot, greater, less

    var id: String { rawValue }

    var label: String {
        switch self {
        case .contains: return loc("contiene")
        case .notContains: return loc("no contiene")
        case .is: return loc("es")
        case .isNot: return loc("no es")
        case .greater: return loc("más de")
        case .less: return loc("menos de")
        }
    }
}

enum SmartSort: String, Codable, CaseIterable, Identifiable {
    case plays, lastPlayed, added, title, artist, album, year, random

    var id: String { rawValue }

    var label: String {
        switch self {
        case .plays: return loc("Más escuchadas")
        case .lastPlayed: return loc("Escuchadas recientemente")
        case .added: return loc("Añadidas recientemente")
        case .title: return loc("Título")
        case .artist: return loc("Artista")
        case .album: return loc("Álbum")
        case .year: return loc("Año (más nuevas)")
        case .random: return loc("Al azar")
        }
    }
}

struct SmartRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var field: SmartField = .artist
    var op: SmartOp = .contains
    var value = ""
}

struct SmartList: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String = "Nueva lista inteligente"
    var matchAll = true
    var rules: [SmartRule] = [SmartRule()]
    var sort: SmartSort = .plays
    var limit: Int?
}
