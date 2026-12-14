import Foundation
import CryptoKit

enum Paths {
    /// Carpeta visible en Archivos ("En mi iPhone › Mi Música") y en el ordenador
    static let documents: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    static let support: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let artwork: URL = {
        let url = support.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let libraryFile = support.appendingPathComponent("library.json")
    static let playlistsFile = support.appendingPathComponent("playlists.json")
    static let favoritesFile = support.appendingPathComponent("favorites.json")
    static let tagOverridesFile = support.appendingPathComponent("etiquetas.json")
    static let smartListsFile = support.appendingPathComponent("listas-inteligentes.json")

    static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "caf", "flac", "mp4"]

    static let playlistCovers: URL = {
        let url = support.appendingPathComponent("PlaylistCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func playlistCover(for id: UUID) -> URL {
        playlistCovers.appendingPathComponent(id.uuidString + ".jpg")
    }

    static func artworkFile(for songID: String) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(songID.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return artwork.appendingPathComponent(name + ".jpg")
    }

    /// Carátulas descargadas de internet para canciones que no traen una
    static let onlineArtwork: URL = {
        let url = support.appendingPathComponent("ArtworkOnline", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// Carátulas que eliges tú (tienen prioridad sobre la del archivo)
    static let customArtwork: URL = {
        let url = support.appendingPathComponent("ArtworkCustom", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func customArtworkFile(for songID: String) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(songID.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return customArtwork.appendingPathComponent(name + ".jpg")
    }

    /// Marca de "carátula borrada": no se usa la del archivo ni la de internet
    static func deletedArtworkMarker(for songID: String) -> URL {
        customArtworkFile(for: songID).appendingPathExtension("borrada")
    }

    /// De qué dirección se bajó la carátula de internet (para no volver a usarla si la borras)
    static func onlineArtworkSource(for songID: String) -> URL {
        onlineArtworkFile(for: songID).appendingPathExtension("url")
    }

    static func onlineArtworkFile(for songID: String) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(songID.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return onlineArtwork.appendingPathComponent(name + ".jpg")
    }

    struct AudioFile: Sendable {
        let relativePath: String
        let size: Int64
        let modified: Double
    }

    /// Recorre Documentos (con subcarpetas) buscando archivos de audio
    static func scanAudioFiles() -> [AudioFile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let basePath = documents.resolvingSymlinksInPath().path
        guard let enumerator = fm.enumerator(at: documents,
                                             includingPropertiesForKeys: keys,
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [AudioFile] = []
        while let url = enumerator.nextObject() as? URL {
            guard audioExtensions.contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            let fullPath = url.resolvingSymlinksInPath().path
            guard fullPath.hasPrefix(basePath) else { continue }
            var relative = String(fullPath.dropFirst(basePath.count))
            while relative.hasPrefix("/") { relative.removeFirst() }
            files.append(AudioFile(relativePath: relative,
                                   size: Int64(values.fileSize ?? 0),
                                   modified: values.contentModificationDate?.timeIntervalSince1970 ?? 0))
        }
        return files
    }

    /// Evita sobrescribir: "canción.mp3" -> "canción 2.mp3"
    static func uniqueDestination(for fileName: String) -> URL {
        var url = documents.appendingPathComponent(fileName)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = documents.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }
}
