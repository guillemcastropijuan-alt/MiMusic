import Foundation
import Observation
import UIKit
import CryptoKit

/// Completa lo que falta (letras, año, género, nº de pista y carátula) usando internet.
/// Solo funciona cuando lo pides: la app sigue funcionando entera sin conexión.
/// Nunca cambia un dato que ya tienes: solo rellena huecos.
@MainActor
@Observable
final class OnlineFiller {
    static let shared = OnlineFiller()

    struct Options: Codable, Equatable {
        var lyrics = true
        var year = true
        var genre = true
        var track = true
        var artwork = true
        var retryNotFound = false
    }

    struct Missing {
        var lyrics = 0, year = 0, genre = 0, track = 0, artwork = 0
    }

    struct Results {
        var lyrics = 0, year = 0, genre = 0, track = 0, artwork = 0
        var total: Int { lyrics + year + genre + track + artwork }
    }

    var options: Options {
        didSet { saveOptions() }
    }
    private(set) var isRunning = false
    private(set) var done = 0
    private(set) var total = 0
    private(set) var current = ""
    private(set) var results = Results()
    private(set) var finished = false
    private(set) var offline = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var tried: Set<String>
    @ObservationIgnored private var lastITunes = Date.distantPast

    private static let triedFile = Paths.support.appendingPathComponent("online_intentados.json")

    private init() {
        if let data = UserDefaults.standard.data(forKey: "onlineOptions"),
           let o = try? JSONDecoder().decode(Options.self, from: data) {
            options = o
        } else {
            options = Options()
        }
        if let data = try? Data(contentsOf: Self.triedFile),
           let set = try? JSONDecoder().decode(Set<String>.self, from: data) {
            tried = set
        } else {
            tried = []
        }
    }

    private func saveOptions() {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: "onlineOptions")
        }
    }

    private func saveTried() {
        if let data = try? JSONEncoder().encode(tried) {
            try? data.write(to: Self.triedFile, options: .atomic)
        }
    }

    // MARK: - Qué falta

    static func needsLyrics(_ s: Song) -> Bool {
        !LyricsStore.hasCustom(for: s.id) && (s.hasLyrics != true || LyricsStore.isDeleted(s.id))
    }

    func missing(in songs: [Song]) -> Missing {
        var m = Missing()
        for s in songs {
            if Self.needsLyrics(s) { m.lyrics += 1 }
            if s.year == nil { m.year += 1 }
            if s.genre == nil { m.genre += 1 }
            if s.trackNumber == nil { m.track += 1 }
            if !s.hasArtwork { m.artwork += 1 }
        }
        return m
    }

    // MARK: - Empezar / parar

    func start(library: LibraryStore) {
        guard !isRunning else { return }
        isRunning = true
        finished = false
        offline = false
        results = Results()
        done = 0
        current = ""
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { [weak self] in
            await self?.run(library: library)
            guard let self else { return }
            self.isRunning = false
            self.finished = true
            self.current = ""
            self.saveTried()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func stop() {
        task?.cancel()
    }

    private func wasTried(_ key: String) -> Bool {
        !options.retryNotFound && tried.contains(key)
    }

    // MARK: - Proceso

    private func run(library: LibraryStore) async {
        let o = options
        let songs = library.songs
        let unknownAlbum = "Álbum desconocido"

        // Grupos: álbumes de verdad por un lado, canciones sueltas por otro
        var albumGroups: [String: [Song]] = [:]
        var loose: [Song] = []
        for s in songs {
            let wantsMeta = (o.year && s.year == nil) || (o.genre && s.genre == nil)
                || (o.track && s.trackNumber == nil) || (o.artwork && !s.hasArtwork)
            guard wantsMeta else { continue }
            if s.album == unknownAlbum || s.album.caseInsensitiveCompare(library.singlesName) == .orderedSame {
                loose.append(s)
            } else {
                albumGroups[s.albumKey, default: []].append(s)
            }
        }
        let albumJobs = albumGroups.values
            .map { group -> [Song] in
                // Usa todas las canciones del álbum, no solo las incompletas, para casar mejor
                let key = group[0].albumKey
                return songs.filter { $0.albumKey == key }
            }
            .filter { !wasTried("album:" + $0[0].albumKey) }
        let looseJobs = loose.filter { !wasTried("song:" + $0.id) }
        let lyricJobs = o.lyrics
            ? songs.filter { Self.needsLyrics($0) && !wasTried("lyrics:" + $0.id) }
            : []

        total = albumJobs.count + looseJobs.count + lyricJobs.count

        // Comprueba que hay internet antes de empezar
        if total > 0, await ITunes.reachable() == false {
            offline = true
            return
        }

        var pending: [String: [TagField: String]] = [:]
        var artworkIDs: Set<String> = []

        func flush() async {
            guard !pending.isEmpty || !artworkIDs.isEmpty else { return }
            await library.fillMissing(pending, reloading: artworkIDs)
            pending = [:]
            artworkIDs = []
        }

        // 1) Álbumes
        for (n, group) in albumJobs.enumerated() {
            if Task.isCancelled { break }
            let first = group[0]
            current = first.album
            let artist = library.splitArtists(first.albumArtist ?? first.artist).first ?? first.artist
            if let album = await iTunesAlbum(artist: artist, album: first.album) {
                var tracks: [ITunes.Track] = []
                if o.track, group.contains(where: { $0.trackNumber == nil }) {
                    tracks = await iTunesTracks(collectionID: album.collectionId)
                }
                var artPath: URL?
                if o.artwork, group.contains(where: { !$0.hasArtwork }) {
                    artPath = await downloadArtwork(Self.isRejected(album.artworkUrl100) ? nil : album.artworkUrl100)
                }
                for s in group {
                    var f: [TagField: String] = [:]
                    if o.year, s.year == nil, let y = album.year { f[.year] = String(y); results.year += 1 }
                    if o.genre, s.genre == nil, let g = album.primaryGenreName { f[.genre] = g; results.genre += 1 }
                    if o.track, s.trackNumber == nil,
                       let t = tracks.first(where: { Match.title($0.trackName ?? "", s.title) }),
                       let num = t.trackNumber {
                        f[.trackNumber] = String(num)
                        if s.discNumber == nil, let d = t.discNumber, (t.discCount ?? 1) > 1 {
                            f[.discNumber] = String(d)
                        }
                        results.track += 1
                    }
                    if !f.isEmpty { pending[s.id] = f }
                    if let artPath, !s.hasArtwork, saveArtwork(artPath, for: s.id, source: album.artworkUrl100) {
                        artworkIDs.insert(s.id)
                        results.artwork += 1
                    }
                }
                if let artPath { try? FileManager.default.removeItem(at: artPath) }
            }
            tried.insert("album:" + first.albumKey)
            done += 1
            if n % 10 == 9 { await flush(); saveTried() }
        }

        // 2) Canciones sueltas (singles o sin álbum)
        for (n, s) in looseJobs.enumerated() {
            if Task.isCancelled { break }
            current = s.title
            let artist = library.splitArtists(s.artist).first ?? s.artist
            if let t = await iTunesSong(artist: artist, title: s.title) {
                var f: [TagField: String] = [:]
                if o.year, s.year == nil, let y = t.year { f[.year] = String(y); results.year += 1 }
                if o.genre, s.genre == nil, let g = t.primaryGenreName { f[.genre] = g; results.genre += 1 }
                if !f.isEmpty { pending[s.id] = f }
                if o.artwork, !s.hasArtwork, let art = t.artworkUrl100, !Self.isRejected(art),
                   let path = await downloadArtwork(art) {
                    if saveArtwork(path, for: s.id, source: art) {
                        artworkIDs.insert(s.id)
                        results.artwork += 1
                    }
                    try? FileManager.default.removeItem(at: path)
                }
            }
            tried.insert("song:" + s.id)
            done += 1
            if n % 10 == 9 { await flush(); saveTried() }
        }
        await flush()

        // 3) Letras (LRCLIB)
        for (n, s) in lyricJobs.enumerated() {
            if Task.isCancelled { break }
            current = s.title
            if let text = await LyricsStore.fetchOnline(for: s) {
                LyricsStore.saveCustom(text, for: s.id)
                results.lyrics += 1
            }
            tried.insert("lyrics:" + s.id)
            done += 1
            if n % 50 == 49 { saveTried() }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    // MARK: - iTunes (gratis, sin cuenta; ~20 consultas por minuto)

    private func throttle() async {
        let wait = 3.2 - Date().timeIntervalSince(lastITunes)
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        lastITunes = Date()
    }

    private func iTunesAlbum(artist: String, album: String) async -> ITunes.Item? {
        await throttle()
        let results = await ITunes.search(term: "\(artist) \(Match.cleanAlbum(album))", entity: "album")
        return results.first { r in
            Match.album(r.collectionName ?? "", album) && Match.artist(r.artistName ?? "", artist)
        }
    }

    private func iTunesTracks(collectionID: Int?) async -> [ITunes.Track] {
        guard let collectionID else { return [] }
        await throttle()
        return await ITunes.lookupTracks(collectionID: collectionID)
    }

    private func iTunesSong(artist: String, title: String) async -> ITunes.Item? {
        await throttle()
        let results = await ITunes.search(term: "\(artist) \(title)", entity: "song")
        return results.first { r in
            Match.title(r.trackName ?? "", title) && Match.artist(r.artistName ?? "", artist)
        }
    }

    // MARK: - Carátulas

    private func downloadArtwork(_ small: String?) async -> URL? {
        guard let small,
              let url = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")),
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              UIImage(data: data) != nil else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        return (try? data.write(to: tmp)) != nil ? tmp : nil
    }

    private func saveArtwork(_ file: URL, for songID: String, source: String?) -> Bool {
        let fm = FileManager.default
        let dest = Paths.onlineArtworkFile(for: songID)
        try? fm.removeItem(at: dest)
        guard (try? fm.copyItem(at: file, to: dest)) != nil else { return false }
        if let source { try? source.write(to: Paths.onlineArtworkSource(for: songID), atomically: true, encoding: .utf8) }
        try? fm.removeItem(at: Paths.deletedArtworkMarker(for: songID))
        return true
    }

    // MARK: - Carátulas descartadas

    private static let rejectedKey = "rejectedArtwork"

    static func reject(_ url: String) {
        var list = UserDefaults.standard.stringArray(forKey: rejectedKey) ?? []
        if !list.contains(url) { list.append(url) }
        UserDefaults.standard.set(list, forKey: rejectedKey)
    }

    static func isRejected(_ url: String?) -> Bool {
        guard let url else { return false }
        return (UserDefaults.standard.stringArray(forKey: rejectedKey) ?? []).contains(url)
    }

    /// Busca otra carátula para estas canciones (un álbum o una canción), sin repetir las borradas
    func findArtwork(for songs: [Song], library: LibraryStore) async -> Bool {
        guard let first = songs.first else { return false }
        let isLoose = first.album == "Álbum desconocido" || library.isSingle(first)
        var candidates: [String] = []
        if !isLoose {
            await throttle()
            let artist = library.splitArtists(first.albumArtist ?? first.artist).first ?? first.artist
            let results = await ITunes.search(term: "\(artist) \(Match.cleanAlbum(first.album))", entity: "album")
            candidates = results.filter { r in
                Match.album(r.collectionName ?? "", first.album) && Match.artist(r.artistName ?? "", artist)
            }.compactMap(\.artworkUrl100)
            // Si no hay otra versión del álbum, prueba con otras búsquedas del mismo artista y título
            if candidates.allSatisfy(Self.isRejected) {
                candidates += results.filter { Match.album($0.collectionName ?? "", first.album) }
                    .compactMap(\.artworkUrl100)
            }
        }
        if candidates.allSatisfy(Self.isRejected) {
            await throttle()
            let artist = library.splitArtists(first.artist).first ?? first.artist
            let results = await ITunes.search(term: "\(artist) \(first.title)", entity: "song")
            candidates += results.filter { r in
                Match.title(r.trackName ?? "", first.title) && Match.artist(r.artistName ?? "", artist)
            }.compactMap(\.artworkUrl100)
        }
        guard let pick = candidates.first(where: { !Self.isRejected($0) }),
              let file = await downloadArtwork(pick) else { return false }
        defer { try? FileManager.default.removeItem(at: file) }
        var saved: [String] = []
        for s in songs where saveArtwork(file, for: s.id, source: pick) { saved.append(s.id) }
        await library.reload(saved)
        return !saved.isEmpty
    }
}

// MARK: - Cliente de la API de búsqueda de iTunes

enum ITunes {
    struct Item: Decodable {
        let collectionId: Int?
        let collectionName: String?
        let artistName: String?
        let trackName: String?
        let releaseDate: String?
        let primaryGenreName: String?
        let artworkUrl100: String?

        var year: Int? { releaseDate.flatMap { Int($0.prefix(4)) } }
    }

    struct Track: Decodable {
        let wrapperType: String?
        let trackName: String?
        let trackNumber: Int?
        let discNumber: Int?
        let discCount: Int?
    }

    private struct Response<T: Decodable>: Decodable { let results: [T] }

    static func reachable() async -> Bool {
        guard let url = URL(string: "https://itunes.apple.com/search?term=test&limit=1") else { return false }
        let req = URLRequest(url: url, timeoutInterval: 10)
        return (try? await URLSession.shared.data(for: req)) != nil
    }

    static func search(term: String, entity: String) async -> [Item] {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "country", value: "ES"),
            URLQueryItem(name: "limit", value: "15")
        ]
        guard let url = comps?.url else { return [] }
        let r: Response<Item>? = await get(url)
        return r?.results ?? []
    }

    static func lookupTracks(collectionID: Int) async -> [Track] {
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(collectionID)&entity=song&country=ES")
        else { return [] }
        let r: Response<Track>? = await get(url)
        return (r?.results ?? []).filter { $0.wrapperType == "track" }
    }

    private static func get<T: Decodable>(_ url: URL, retry: Bool = true) async -> T? {
        let req = URLRequest(url: url, timeoutInterval: 20)
        guard let (data, response) = try? await URLSession.shared.data(for: req) else { return nil }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (code == 403 || code == 429), retry {
            // Demasiadas consultas: espera un minuto y prueba otra vez
            try? await Task.sleep(for: .seconds(60))
            return await get(url, retry: false)
        }
        guard code == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Comparar nombres sin fallar por tildes, mayúsculas o "(Remastered)"

enum Match {
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Quita "(Deluxe Edition)", "[Remastered]", " - EP", " - Single"…
    static func cleanAlbum(_ s: String) -> String {
        var t = s
        for pattern in [#"\s*[\(\[][^\)\]]*[\)\]]"#, #"\s+-\s+(EP|Single)$"#] {
            t = t.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func album(_ a: String, _ b: String) -> Bool {
        let x = normalize(cleanAlbum(a)), y = normalize(cleanAlbum(b))
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || (min(x.count, y.count) >= 4 && (x.hasPrefix(y) || y.hasPrefix(x)))
    }

    static func title(_ a: String, _ b: String) -> Bool {
        let clean: (String) -> String = { s in
            var t = s.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with)[^\)\]]*[\)\]]"#, with: "",
                                           options: [.regularExpression, .caseInsensitive])
            t = t.replacingOccurrences(of: #"\s+-\s+.*(remaster|version|edit|mix).*$"#, with: "",
                                       options: [.regularExpression, .caseInsensitive])
            return normalize(t)
        }
        let x = clean(a), y = clean(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y
    }

    static func artist(_ a: String, _ b: String) -> Bool {
        let x = normalize(a), y = normalize(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || x.contains(y) || y.contains(x)
    }
}

// MARK: - Mejorar carátulas de poca resolución

extension OnlineFiller {
    /// Busca la MISMA carátula que ya tiene este grupo de canciones (un álbum), pero en
    /// grande, y la cambia. Solo la cambia si la nueva se parece de verdad a la que hay
    /// (así nunca te pone otra portada distinta). Primero en Apple; si no, en Album of the Year.
    /// Devuelve cuántas canciones ha mejorado.
    func upgradeArtwork(for songs: [Song], library: LibraryStore) async -> Int {
        guard let first = songs.first,
              let current = UIImage(contentsOfFile: Paths.artworkFile(for: first.id).path),
              let reference = ArtworkFingerprint(current) else { return 0 }
        var candidates: [String] = []
        let isLoose = first.album == "Álbum desconocido" || library.isSingle(first)
        let artist = library.splitArtists(first.albumArtist ?? first.artist).first ?? first.artist
        if !isLoose {
            await throttle()
            let results = await ITunes.search(term: "\(artist) \(Match.cleanAlbum(first.album))", entity: "album")
            candidates += results.filter { Match.album($0.collectionName ?? "", first.album) }.compactMap(\.artworkUrl100)
        }
        if candidates.isEmpty {
            await throttle()
            let songArtist = library.splitArtists(first.artist).first ?? first.artist
            let results = await ITunes.search(term: "\(songArtist) \(first.title)", entity: "song")
            candidates += results.filter { Match.title($0.trackName ?? "", first.title) }.compactMap(\.artworkUrl100)
        }
        var urls: [URL] = []
        var seen = Set<String>()
        for small in candidates where seen.insert(small).inserted && urls.count < 4 {
            if let u = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")) { urls.append(u) }
        }
        if let n = await tryCandidates(urls, songs: songs, reference: reference, library: library) { return n }
        if !isLoose {
            let aoty = await AlbumOfTheYear.covers(artist: artist, album: Match.cleanAlbum(first.album))
            if let n = await tryCandidates(aoty, songs: songs, reference: reference, library: library) { return n }
        }
        return 0
    }

    /// Descarga cada opción y se queda con la primera que sea la misma portada (y grande)
    private func tryCandidates(_ urls: [URL], songs: [Song], reference: ArtworkFingerprint,
                               library: LibraryStore) async -> Int? {
        guard let first = songs.first else { return nil }
        for url in urls {
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.setValue(AlbumOfTheYear.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let big = UIImage(data: data),
                  min(big.size.width, big.size.height) * big.scale >= 600,
                  let fp = ArtworkFingerprint(big),
                  fp.distance(to: reference) < 0.11,
                  let jpeg = big.jpegData(compressionQuality: 0.9) else { continue }
            var changed: [String] = []
            for s in songs {
                if s.id != first.id {
                    guard let img = UIImage(contentsOfFile: Paths.artworkFile(for: s.id).path),
                          let p = ArtworkFingerprint(img), p.distance(to: reference) < 0.08 else { continue }
                }
                if (try? jpeg.write(to: Paths.customArtworkFile(for: s.id), options: .atomic)) != nil {
                    try? FileManager.default.removeItem(at: Paths.deletedArtworkMarker(for: s.id))
                    changed.append(s.id)
                }
            }
            await library.reload(changed)
            return changed.count
        }
        return nil
    }
}

/// Portadas de albumoftheyear.org: busca el álbum y coge la imagen grande de su página
enum AlbumOfTheYear {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static func html(_ url: URL) async -> String? {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, range: range).compactMap { m in
            Range(m.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    static func covers(artist: String, album: String) async -> [URL] {
        var comps = URLComponents(string: "https://www.albumoftheyear.org/search/albums/")
        comps?.queryItems = [URLQueryItem(name: "q", value: "\(artist) \(album)")]
        guard let searchURL = comps?.url, let page = await html(searchURL) else { return [] }
        var links: [String] = []
        for l in matches(#"href="(/album/\d+-[^"]+\.php)""#, in: page) where !links.contains(l) {
            links.append(l)
            if links.count == 2 { break }
        }
        var out: [URL] = []
        for link in links {
            guard let url = URL(string: "https://www.albumoftheyear.org" + link),
                  let albumPage = await html(url) else { continue }
            if let og = matches(#"property="og:image" content="([^"]+)""#, in: albumPage).first
                ?? matches(#"content="([^"]+)" property="og:image""#, in: albumPage).first,
               let u = URL(string: og) {
                out.append(u)
            }
        }
        return out
    }
}

/// Huella de una imagen: la foto reducida a 8×8 en color, para saber si dos carátulas
/// son la misma aunque tengan distinto tamaño o compresión
struct ArtworkFingerprint {
    let values: [Double]

    init?(_ image: UIImage) {
        guard let cg = image.cgImage else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var v: [Double] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            v += [Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])].map { $0 / 255 }
        }
        values = v
    }

    /// 0 = iguales, 1 = totalmente distintas
    func distance(to other: ArtworkFingerprint) -> Double {
        zip(values, other.values).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(values.count)
    }
}
