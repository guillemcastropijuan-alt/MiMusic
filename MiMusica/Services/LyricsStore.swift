import Foundation
import CryptoKit

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

struct Lyrics {
    enum Source { case custom, lrcFile, embedded }
    let text: String
    let source: Source
    /// Si la letra trae tiempos ([01:23.45]), las líneas sincronizadas
    let synced: [LyricLine]?
}

/// Letras: primero la que hayas escrito o descargado en la app, luego un .lrc
/// junto a la canción y por último la que lleva el propio archivo
enum LyricsStore {
    static let folder: URL = {
        let url = Paths.support.appendingPathComponent("Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func customFile(for songID: String) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(songID.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".lrc")
    }

    static func hasCustom(for songID: String) -> Bool {
        FileManager.default.fileExists(atPath: customFile(for: songID).path)
    }

    /// Marca de "letra borrada": no se usa la del archivo ni la del .lrc
    private static func ignoreFile(for songID: String) -> URL {
        customFile(for: songID).appendingPathExtension("borrada")
    }

    static func isDeleted(_ songID: String) -> Bool {
        FileManager.default.fileExists(atPath: ignoreFile(for: songID).path)
    }

    /// Borra la letra (también deja de usar la que trae el archivo) para buscar otra
    static func delete(for songID: String) {
        try? FileManager.default.removeItem(at: customFile(for: songID))
        FileManager.default.createFile(atPath: ignoreFile(for: songID).path, contents: Data())
    }

    static func load(for song: Song) async -> Lyrics? {
        if let text = readText(customFile(for: song.id)) {
            return make(text, .custom)
        }
        if isDeleted(song.id) { return nil }
        if let text = readText(song.lrcURL) {
            return make(text, .lrcFile)
        }
        if let text = await MetadataReader.embeddedLyrics(for: song.url) {
            return make(text, .embedded)
        }
        return nil
    }

    /// Guarda tu versión de la letra (si está vacía, se borra y vuelve a la del archivo)
    static func saveCustom(_ text: String, for songID: String) {
        let url = customFile(for: songID)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else {
            try? Data(text.utf8).write(to: url, options: .atomic)
            try? FileManager.default.removeItem(at: ignoreFile(for: songID))
            // Y también dentro del archivo de la canción, para que viaje con ella
            if EmbeddedLyricsWriter.isEnabled {
                let file = Paths.documents.appendingPathComponent(songID)
                Task.detached(priority: .utility) { await EmbeddedLyricsWriter.write(text, to: file) }
            }
        }
    }

    /// Convierte líneas con tiempo a formato LRC
    static func makeLRC(_ lines: [(time: Double?, text: String)]) -> String {
        lines.map { line in
            guard let t = line.time else { return line.text }
            let m = Int(t) / 60
            let sec = t - Double(m * 60)
            return String(format: "[%02d:%05.2f]", m, sec) + line.text
        }.joined(separator: "\n")
    }

    /// Texto sin las marcas de tiempo
    static func plainText(_ text: String) -> String {
        text.components(separatedBy: .newlines).map { raw in
            var line = Substring(raw.trimmingCharacters(in: .whitespaces))
            while line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                  parseTimestamp(line[line.index(after: line.startIndex)..<close]) != nil {
                line = line[line.index(after: close)...]
            }
            return line.trimmingCharacters(in: .whitespaces)
        }.joined(separator: "\n")
    }

    // MARK: - Búsqueda en internet (LRCLIB, gratis y sin cuenta)

    private struct LrclibResult: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    static func fetchOnline(for song: Song) async -> String? {
        guard OnlineLyrics.search else { return nil }
        let base = "https://lrclib.net/api/"
        let artist = song.artist == "Artista desconocido" ? "" : song.artist

        // 1) Búsqueda exacta por título, artista, álbum y duración
        if !artist.isEmpty, song.duration > 0,
           var comps = URLComponents(string: base + "get") {
            comps.queryItems = [
                URLQueryItem(name: "track_name", value: song.title),
                URLQueryItem(name: "artist_name", value: artist),
                URLQueryItem(name: "album_name", value: song.album),
                URLQueryItem(name: "duration", value: String(Int(song.duration.rounded())))
            ]
            if let url = comps.url,
               let result: LrclibResult = await request(url),
               let text = best(result) {
                return text
            }
        }

        // 2) Búsqueda más amplia por título y artista
        guard var comps = URLComponents(string: base + "search") else { return nil }
        var items = [URLQueryItem(name: "track_name", value: song.title)]
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        comps.queryItems = items
        guard let url = comps.url,
              let results: [LrclibResult] = await request(url) else { return nil }
        return results.lazy.compactMap { best($0) }.first
    }

    private static func best(_ r: LrclibResult) -> String? {
        for candidate in [r.syncedLyrics, r.plainLyrics] {
            if let c = candidate, !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return c }
        }
        return nil
    }

    private static func request<T: Decodable>(_ url: URL) async -> T? {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("MyMusic/1.0 (https://nouappsbcn.github.io/mymusic)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Utilidades

    private static func readText(_ url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let text = (try? String(contentsOf: url, encoding: .utf8))
            ?? (try? String(contentsOf: url, encoding: .isoLatin1))
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private static func make(_ text: String, _ source: Lyrics.Source) -> Lyrics {
        Lyrics(text: text, source: source, synced: parseLRC(text))
    }

    /// Lee líneas tipo "[01:23.45]texto" (admite varias marcas por línea)
    static func parseLRC(_ text: String) -> [LyricLine]? {
        var entries: [(Double, String)] = []
        for rawLine in text.components(separatedBy: .newlines) {
            var line = Substring(rawLine.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                let tag = line[line.index(after: line.startIndex)..<close]
                guard let t = parseTimestamp(tag) else { break }
                times.append(t)
                line = line[line.index(after: close)...]
            }
            let lyric = line.trimmingCharacters(in: .whitespaces)
            for t in times { entries.append((t, lyric)) }
        }
        guard entries.count >= 3 else { return nil }
        return entries
            .sorted { $0.0 < $1.0 }
            .enumerated()
            .map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }

    /// "01:23.45" o "1:23" -> 83.45
    private static func parseTimestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]),
              let seconds = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else { return nil }
        return minutes * 60 + seconds
    }
}
