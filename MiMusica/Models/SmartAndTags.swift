import Foundation

// MARK: - Editor de etiquetas

/// Campos que se pueden corregir dentro de la app
enum TagField: String, CaseIterable, Identifiable, Codable {
    case title, artist, albumArtist, album, discNumber, trackNumber, year, genre

    var id: String { rawValue }

    var label: String {
        switch self {
        case .title: return "Título"
        case .artist: return "Artista"
        case .albumArtist: return "Artista del álbum"
        case .album: return "Álbum"
        case .discNumber: return "Nº de disco"
        case .trackNumber: return "Nº de pista"
        case .year: return "Año"
        case .genre: return "Género"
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
        case .title: return "Título"
        case .artist: return "Artista"
        case .albumArtist: return "Artista del álbum"
        case .album: return "Álbum"
        case .genre: return "Género"
        case .year: return "Año"
        case .plays: return "Escuchas"
        case .addedDays: return "Añadida hace (días)"
        case .playedDays: return "Escuchada hace (días)"
        case .favorite: return "Favorita"
        case .minutes: return "Duración (min)"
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
        case .contains: return "contiene"
        case .notContains: return "no contiene"
        case .is: return "es"
        case .isNot: return "no es"
        case .greater: return "más de"
        case .less: return "menos de"
        }
    }
}

enum SmartSort: String, Codable, CaseIterable, Identifiable {
    case plays, lastPlayed, added, title, artist, album, year, random

    var id: String { rawValue }

    var label: String {
        switch self {
        case .plays: return "Más escuchadas"
        case .lastPlayed: return "Escuchadas recientemente"
        case .added: return "Añadidas recientemente"
        case .title: return "Título"
        case .artist: return "Artista"
        case .album: return "Álbum"
        case .year: return "Año (más nuevas)"
        case .random: return "Al azar"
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
