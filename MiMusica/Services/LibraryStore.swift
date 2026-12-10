import Foundation
import Observation

/// Biblioteca: canciones (leídas de la carpeta Documentos) y playlists
@MainActor
@Observable
final class LibraryStore {
    var songs: [Song] = []
    var playlists: [Playlist] = []
    private(set) var isScanning = false

    @ObservationIgnored private var pendingRescan = false

    init() {
        songs = Self.loadJSON([Song].self, from: Paths.libraryFile) ?? []
        playlists = Self.loadJSON([Playlist].self, from: Paths.playlistsFile) ?? []
    }

    // MARK: - Escaneo

    func rescan() async {
        if isScanning { pendingRescan = true; return }
        isScanning = true
        repeat {
            pendingRescan = false
            await performScan()
        } while pendingRescan
        isScanning = false
    }

    private func performScan() async {
        let files = await Task.detached { Paths.scanAudioFiles() }.value
        let known = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        var result: [Song] = []
        for file in files {
            if let old = known[file.relativePath],
               old.fileSize == file.size,
               abs(old.modified - file.modified) < 1 {
                result.append(old)
            } else {
                ArtworkCache.shared.remove(file.relativePath)
                result.append(await MetadataReader.read(file))
            }
        }
        result.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if result != songs {
            songs = result
            saveLibrary()
        }
    }

    // MARK: - Importar / borrar

    func importFiles(_ urls: [URL]) async {
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            let destination = Paths.uniqueDestination(for: url.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                print("Error importando \(url.lastPathComponent): \(error)")
            }
            if access { url.stopAccessingSecurityScopedResource() }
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

    var albums: [Album] {
        Dictionary(grouping: songs, by: \.album)
            .map { name, albumSongs in
                let artists = Set(albumSongs.map(\.artist))
                let sorted = albumSongs.sorted { a, b in
                    switch (a.trackNumber, b.trackNumber) {
                    case let (x?, y?) where x != y: return x < y
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: return a.title.localizedStandardCompare(b.title) == .orderedAscending
                    }
                }
                return Album(name: name,
                             artist: artists.count == 1 ? (artists.first ?? "") : "Varios artistas",
                             songs: sorted)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
