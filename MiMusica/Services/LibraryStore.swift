import Foundation
import Observation

/// Biblioteca: canciones (leídas de la carpeta Documentos), playlists y favoritas
@MainActor
@Observable
final class LibraryStore {
    private(set) var songs: [Song] = []
    var playlists: [Playlist] = []
    private(set) var favorites: Set<String> = []
    /// Nombres de artista que no se separan (Tyler, The Creator…)
    private(set) var artistExceptions: [String] = []

    private(set) var isScanning = false
    /// Progreso del escaneo cuando hay canciones nuevas que leer
    private(set) var scanDone = 0
    private(set) var scanTotal = 0

    @ObservationIgnored private var pendingRescan = false
    @ObservationIgnored private var forceNext = false

    // Cachés (se recalculan solo cuando cambian las canciones o las excepciones)
    @ObservationIgnored private var cacheVersion = 0
    @ObservationIgnored private var albumsCache: (version: Int, value: [Album])?
    @ObservationIgnored private var artistsCache: (version: Int, value: [ArtistEntry])?
    @ObservationIgnored private var albumArtistsCache: (version: Int, value: [ArtistEntry])?

    init() {
        songs = Self.loadJSON([Song].self, from: Paths.libraryFile) ?? []
        playlists = Self.loadJSON([Playlist].self, from: Paths.playlistsFile) ?? []
        favorites = Set(Self.loadJSON([String].self, from: Paths.favoritesFile) ?? [])
        artistExceptions = UserDefaults.standard.stringArray(forKey: "artistExceptions")
            ?? ArtistSplitter.defaultExceptions
    }

    // MARK: - Escaneo

    /// force = volver a leer las etiquetas de todas las canciones
    func rescan(force: Bool = false) async {
        if force { forceNext = true }
        if isScanning { pendingRescan = true; return }
        isScanning = true
        repeat {
            pendingRescan = false
            let f = forceNext
            forceNext = false
            await performScan(force: f)
        } while pendingRescan
        isScanning = false
        scanDone = 0
        scanTotal = 0
    }

    private func performScan(force: Bool) async {
        let files = await Task.detached { Paths.scanAudioFiles() }.value
        let known = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let firstScan = known.isEmpty
        let now = Date().timeIntervalSince1970

        let toRead = files.filter { file in
            guard !force, let old = known[file.relativePath] else { return true }
            return old.metadataVersion != MetadataReader.version
                || old.fileSize != file.size
                || abs(old.modified - file.modified) >= 1
        }

        let currentPaths = Set(files.map(\.relativePath))
        // Quita de la lista las canciones cuyo archivo ya no existe
        var result: [Song] = songs.filter { currentPaths.contains($0.id) }
        var indexByID = Dictionary(result.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })

        scanTotal = toRead.count
        scanDone = 0
        var count = 0

        for file in toRead {
            ArtworkCache.shared.remove(file.relativePath)
            var song = await MetadataReader.read(file)
            if let old = known[song.id] {
                song.addedAt = old.addedAt ?? old.modified
            } else {
                song.addedAt = firstScan ? file.modified : now
            }
            if let i = indexByID[song.id] {
                result[i] = song
            } else {
                indexByID[song.id] = result.count
                result.append(song)
            }
            count += 1
            if count % 20 == 0 { scanDone = count }
            // Con muchas canciones nuevas, enseña y guarda el progreso cada 100
            if count % 100 == 0 { publish(result) }
        }
        publish(result)
    }

    private func publish(_ list: [Song]) {
        let sorted = list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if sorted != songs {
            songs = sorted
            cacheVersion += 1
            saveLibrary()
        }
    }

    // MARK: - Importar / borrar

    func importFiles(_ urls: [URL]) async {
        let fm = FileManager.default
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            // Si ya hay un archivo con el mismo nombre y tamaño, no lo vuelve a copiar
            let existing = Paths.documents.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: existing.path),
               let a = try? fm.attributesOfItem(atPath: existing.path)[.size] as? NSNumber,
               let b = try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber,
               a == b {
                continue
            }

            let destination = Paths.uniqueDestination(for: url.lastPathComponent)
            do {
                try fm.copyItem(at: url, to: destination)
            } catch {
                print("Error importando \(url.lastPathComponent): \(error)")
            }
        }
        await rescan()
    }

    func delete(_ song: Song) {
        try? FileManager.default.removeItem(at: song.url)
        try? FileManager.default.removeItem(at: Paths.artworkFile(for: song.id))
        ArtworkCache.shared.remove(song.id)
        songs.removeAll { $0.id == song.id }
        cacheVersion += 1
        for i in playlists.indices {
            playlists[i].songIDs.removeAll { $0 == song.id }
        }
        favorites.remove(song.id)
        saveLibrary()
        savePlaylists()
        saveFavorites()
    }

    // MARK: - Favoritas

    func isFavorite(_ song: Song) -> Bool { favorites.contains(song.id) }

    func toggleFavorite(_ song: Song) {
        if favorites.contains(song.id) { favorites.remove(song.id) } else { favorites.insert(song.id) }
        saveFavorites()
    }

    var favoriteSongs: [Song] { songs.filter { favorites.contains($0.id) } }

    // MARK: - Excepciones de artistas

    func setArtistExceptions(_ list: [String]) {
        artistExceptions = list
        UserDefaults.standard.set(list, forKey: "artistExceptions")
        cacheVersion += 1
    }

    func splitArtists(_ raw: String) -> [String] {
        ArtistSplitter.split(raw, exceptions: artistExceptions)
    }

    // MARK: - Consultas

    func search(_ text: String) -> [Song] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return songs }
        return songs.filter {
            $0.title.localizedStandardContains(query) ||
            $0.artist.localizedStandardContains(query) ||
            $0.album.localizedStandardContains(query)
        }
    }

    var recentlyAdded: [Song] {
        Array(songs.sorted { ($0.addedAt ?? $0.modified) > ($1.addedAt ?? $1.modified) }.prefix(200))
    }

    var albums: [Album] {
        _ = songs.count // para que las vistas se actualicen cuando cambian las canciones
        if let c = albumsCache, c.version == cacheVersion { return c.value }
        let value = Self.buildAlbums(from: songs)
        albumsCache = (cacheVersion, value)
        return value
    }

    func album(withID id: String) -> Album? {
        albums.first { $0.id == id }
    }

    private static func buildAlbums(from list: [Song]) -> [Album] {
        Dictionary(grouping: list, by: \.albumKey)
            .map { key, albumSongs in
                let sorted = albumSongs.sorted { $0.isBeforeInAlbum($1) }
                let artistName: String
                if let aa = albumSongs.first(where: { $0.albumArtist != nil })?.albumArtist {
                    artistName = aa
                } else {
                    let artists = Set(albumSongs.map(\.artist))
                    artistName = artists.count == 1 ? (artists.first ?? "") : "Varios artistas"
                }
                return Album(id: key, name: albumSongs.first?.album ?? "", artist: artistName, songs: sorted)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Artistas individuales. albumArtists = usar el artista de álbum (o el de la canción si no hay)
    func artists(albumArtists: Bool) -> [ArtistEntry] {
        _ = songs.count
        _ = artistExceptions.count
        if albumArtists, let c = albumArtistsCache, c.version == cacheVersion { return c.value }
        if !albumArtists, let c = artistsCache, c.version == cacheVersion { return c.value }

        var names: [String: String] = [:]     // clave en minúsculas -> nombre tal cual
        var songsByKey: [String: [Song]] = [:]
        for song in songs {
            let raw = albumArtists ? (song.albumArtist ?? song.artist) : song.artist
            for name in splitArtists(raw) {
                let key = name.lowercased()
                if names[key] == nil { names[key] = name }
                songsByKey[key, default: []].append(song)
            }
        }
        let value = songsByKey.map { key, list in
            ArtistEntry(id: key,
                        name: names[key] ?? key,
                        songs: list.sortedForBrowsing(),
                        albums: Self.buildAlbums(from: list))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        if albumArtists { albumArtistsCache = (cacheVersion, value) } else { artistsCache = (cacheVersion, value) }
        return value
    }

    func groups(for kind: GroupKind) -> [SongGroup] {
        switch kind {
        case .genre:
            var names: [String: String] = [:]
            var byKey: [String: [Song]] = [:]
            for song in songs {
                let genres = song.genre.map(ArtistSplitter.splitGenres) ?? []
                for g in (genres.isEmpty ? ["Sin género"] : genres) {
                    let key = g.lowercased()
                    if names[key] == nil { names[key] = g }
                    byKey[key, default: []].append(song)
                }
            }
            return byKey
                .map { SongGroup(id: $0.key, title: names[$0.key] ?? $0.key, songs: $0.value.sortedForBrowsing()) }
                .sorted { a, b in
                    if a.title == "Sin género" { return false }
                    if b.title == "Sin género" { return true }
                    return a.title.localizedStandardCompare(b.title) == .orderedAscending
                }
        case .year:
            return Dictionary(grouping: songs) { $0.year ?? 0 }
                .map { year, list in
                    SongGroup(id: "\(year)", title: year == 0 ? "Sin año" : "\(year)", songs: list.sortedForBrowsing())
                }
                .sorted { a, b in
                    let ya = Int(a.id) ?? 0, yb = Int(b.id) ?? 0
                    if ya == 0 { return false }
                    if yb == 0 { return true }
                    return ya > yb
                }
        }
    }

    func songs(in playlist: Playlist) -> [Song] {
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return playlist.songIDs.compactMap { byID[$0] }
    }

    func songs(withIDs ids: [String]) -> [Song] {
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byID[$0] }
    }

    // MARK: - Playlists

    @discardableResult
    func createPlaylist(named name: String) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let playlist = Playlist(name: trimmed.isEmpty ? "Nueva playlist" : trimmed)
        playlists.append(playlist)
        savePlaylists()
        return playlist
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = trimmed
        savePlaylists()
    }

    func deletePlaylists(at offsets: IndexSet) {
        playlists.remove(atOffsets: offsets)
        savePlaylists()
    }

    func add(_ songIDs: [String], to id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        for songID in songIDs where !playlists[i].songIDs.contains(songID) {
            playlists[i].songIDs.append(songID)
        }
        savePlaylists()
    }

    func setSongs(_ newSongs: [Song], for id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].songIDs = newSongs.map(\.id)
        savePlaylists()
    }

    // MARK: - Guardado

    private func saveLibrary() { Self.writeJSON(songs, to: Paths.libraryFile) }
    private func savePlaylists() { Self.writeJSON(playlists, to: Paths.playlistsFile) }
    private func saveFavorites() { Self.writeJSON(Array(favorites), to: Paths.favoritesFile) }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
