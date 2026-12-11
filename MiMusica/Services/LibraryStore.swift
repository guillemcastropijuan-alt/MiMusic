import Foundation
import Observation

/// Biblioteca: canciones (leídas de la carpeta Documentos) y playlists
@MainActor
@Observable
final class LibraryStore {
    var songs: [Song] = []
    var playlists: [Playlist] = []
    private(set) var isScanning = false
    /// Progreso del escaneo cuando hay canciones nuevas que leer
    private(set) var scanDone = 0
    private(set) var scanTotal = 0

    @ObservationIgnored private var pendingRescan = false
    @ObservationIgnored private var forceNext = false

    init() {
        songs = Self.loadJSON([Song].self, from: Paths.libraryFile) ?? []
        playlists = Self.loadJSON([Playlist].self, from: Paths.playlistsFile) ?? []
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
        var sinceSave = 0

        for file in toRead {
            ArtworkCache.shared.remove(file.relativePath)
            let song = await MetadataReader.read(file)
            if let i = indexByID[song.id] {
                result[i] = song
            } else {
                indexByID[song.id] = result.count
                result.append(song)
            }
            sinceSave += 1
            if sinceSave % 20 == 0 { scanDone = sinceSave }
            // Con muchas canciones nuevas, enseña y guarda el progreso cada 100
            if sinceSave % 100 == 0 { publish(result) }
        }
        publish(result)
    }

    private func publish(_ list: [Song]) {
        let sorted = list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if sorted != songs {
            songs = sorted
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
        for i in playlists.indices {
            playlists[i].songIDs.removeAll { $0 == song.id }
        }
        saveLibrary()
        savePlaylists()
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

    func song(withID id: String) -> Song? {
        songs.first { $0.id == id }
    }

    var albums: [Album] {
        Dictionary(grouping: songs, by: \.album)
            .map { name, albumSongs in
                let artists = Set(albumSongs.map(\.artist))
                return Album(name: name,
                             artist: artists.count == 1 ? (artists.first ?? "") : "Varios artistas",
                             songs: albumSongs.sortedForBrowsing())
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func groups(for kind: GroupKind) -> [SongGroup] {
        switch kind {
        case .artist:
            return Dictionary(grouping: songs, by: \.artist)
                .map { SongGroup(id: $0.key, title: $0.key, songs: $0.value.sortedForBrowsing()) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .genre:
            return Dictionary(grouping: songs) { $0.genre ?? "Sin género" }
                .map { SongGroup(id: $0.key, title: $0.key, songs: $0.value.sortedForBrowsing()) }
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

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
