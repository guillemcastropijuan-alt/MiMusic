import Foundation

struct Song: Identifiable, Codable, Hashable, Sendable {
    /// Ruta relativa dentro de la carpeta Documentos de la app
    let id: String
    var title: String
    var artist: String
    var album: String
    var trackNumber: Int?
    var duration: Double
    var hasArtwork: Bool
    var fileSize: Int64
    var modified: Double

    var url: URL { Paths.documents.appendingPathComponent(id) }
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

extension Double {
    /// 125 -> "2:05"
    var mmss: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let s = Int(self)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
