import Foundation
import Observation
import UIKit

/// Biblioteca: canciones (leídas de la carpeta Documentos), playlists y favoritas
@MainActor
@Observable
final class LibraryStore {
    /// Canciones que se ven (sin las excluidas)
    private(set) var songs: [Song] = []
    /// Todas, también las excluidas
    private(set) var allSongs: [Song] = []
    /// Audios que no quieres ver en la biblioteca (Ajustes › Excluir)
    private(set) var excluded: Set<String> = []
    var playlists: [Playlist] = []
    private(set) var favorites: Set<String> = []
    /// Nombres de artista que no se separan (Tyler, The Creator…)
    private(set) var artistExceptions: [String] = []
    /// Canciones sueltas agrupadas con el álbum "Singles": se apartan de Álbumes
    private(set) var hideSingles = true
    private(set) var singlesName = "Singles"
    /// Correcciones de etiquetas hechas en la app (por canción)
    private(set) var tagOverrides: [String: TagOverride] = [:]
    private(set) var smartLists: [SmartList] = []
    /// Cambia cuando cambia la foto de alguna playlist (para refrescar las vistas)
    private(set) var coversVersion = 0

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
        allSongs = Self.loadJSON([Song].self, from: Paths.libraryFile) ?? []
        excluded = Set(Self.loadJSON([String].self, from: Self.excludedFile) ?? [])
        songs = allSongs.filter { !excluded.contains($0.id) }
        playlists = Self.loadJSON([Playlist].self, from: Paths.playlistsFile) ?? []
        favorites = Set(Self.loadJSON([String].self, from: Paths.favoritesFile) ?? [])
        artistExceptions = UserDefaults.standard.stringArray(forKey: "artistExceptions")
            ?? ArtistSplitter.defaultExceptions
        hideSingles = UserDefaults.standard.object(forKey: "hideSingles") as? Bool ?? true
        singlesName = UserDefaults.standard.string(forKey: "singlesName") ?? "Singles"
        tagOverrides = Self.loadJSON([String: TagOverride].self, from: Paths.tagOverridesFile) ?? [:]
        smartLists = Self.loadJSON([SmartList].self, from: Paths.smartListsFile) ?? []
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
        let known = Dictionary(allSongs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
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
        var result: [Song] = allSongs.filter { currentPaths.contains($0.id) }
        var indexByID = Dictionary(result.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })

        scanTotal = toRead.count
        scanDone = 0
        var count = 0

        for file in toRead {
            ArtworkCache.shared.remove(file.relativePath)
            var song = await MetadataReader.read(file)
            if let override = tagOverrides[song.id] { song = override.apply(to: song) }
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
        if sorted != allSongs {
            allSongs = sorted
            applyExclusion()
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
        allSongs.removeAll { $0.id == song.id }
        applyExclusion()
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

    // MARK: - Editor de etiquetas

    /// Cambia campos en varias canciones. Un valor vacío vuelve a lo que pone el archivo.
    func updateTags(_ changes: [TagField: String], for ids: [String]) async {
        guard !changes.isEmpty else { return }
        for id in ids {
            var o = tagOverrides[id] ?? TagOverride()
            for (field, raw) in changes {
                let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                o[field] = v.isEmpty ? nil : v
            }
            tagOverrides[id] = o.isEmpty ? nil : o
        }
        Self.writeJSON(tagOverrides, to: Paths.tagOverridesFile)
        await reload(ids)
    }

    /// Datos encontrados en internet: solo rellena los campos que faltan
    func fillMissing(_ perSong: [String: [TagField: String]], reloading extra: Set<String> = []) async {
        var touched = extra
        for (id, fields) in perSong {
            var o = tagOverrides[id] ?? TagOverride()
            for (field, value) in fields where o[field] == nil && !value.isEmpty {
                o[field] = value
            }
            tagOverrides[id] = o.isEmpty ? nil : o
            touched.insert(id)
        }
        guard !touched.isEmpty else { return }
        Self.writeJSON(tagOverrides, to: Paths.tagOverridesFile)
        await reload(Array(touched))
    }

    /// Vuelve a leer esas canciones del archivo y aplica las correcciones
    func reload(_ ids: [String]) async {
        var list = allSongs
        let positions = Dictionary(list.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in ids {
            guard let i = positions[id] else { continue }
            let old = list[i]
            let file = Paths.AudioFile(relativePath: id, size: old.fileSize, modified: old.modified)
            var fresh = await MetadataReader.read(file)
            ArtworkCache.shared.remove(id)
            fresh.addedAt = old.addedAt
            if let o = tagOverrides[id] { fresh = o.apply(to: fresh) }
            list[i] = fresh
        }
        publish(list)
    }

    /// Cambiar la carátula de una o varias canciones (un álbum entero) por una foto tuya
    func setCustomArtwork(_ imageData: Data, for ids: [String]) async {
        guard let image = UIImage(data: imageData) else { return }
        let side: CGFloat = 600
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        guard let jpeg = square.jpegData(compressionQuality: 0.85) else { return }
        for id in ids {
            try? jpeg.write(to: Paths.customArtworkFile(for: id), options: .atomic)
            try? FileManager.default.removeItem(at: Paths.deletedArtworkMarker(for: id))
        }
        await reload(ids)
    }

    /// Borrar la carátula (la que sea: tuya, del archivo o de internet). La de internet queda
    /// apuntada para que al volver a buscar no salga la misma.
    func deleteArtwork(for ids: [String]) async {
        let fm = FileManager.default
        for id in ids {
            if let url = try? String(contentsOf: Paths.onlineArtworkSource(for: id), encoding: .utf8) {
                OnlineFiller.reject(url)
            }
            try? fm.removeItem(at: Paths.onlineArtworkFile(for: id))
            try? fm.removeItem(at: Paths.onlineArtworkSource(for: id))
            try? fm.removeItem(at: Paths.customArtworkFile(for: id))
            fm.createFile(atPath: Paths.deletedArtworkMarker(for: id).path, contents: Data())
        }
        await reload(ids)
    }

    /// Volver a la carátula del archivo
    func removeCustomArtwork(for ids: [String]) async {
        for id in ids {
            try? FileManager.default.removeItem(at: Paths.customArtworkFile(for: id))
            try? FileManager.default.removeItem(at: Paths.deletedArtworkMarker(for: id))
        }
        await reload(ids)
    }

    func hasCustomArtwork(_ ids: [String]) -> Bool {
        ids.contains { FileManager.default.fileExists(atPath: Paths.customArtworkFile(for: $0).path) }
    }

    func hasTagEdits(_ song: Song) -> Bool { tagOverrides[song.id] != nil }

    // MARK: - Listas inteligentes

    func saveSmartList(_ list: SmartList) {
        if let i = smartLists.firstIndex(where: { $0.id == list.id }) {
            smartLists[i] = list
        } else {
            smartLists.append(list)
        }
        Self.writeJSON(smartLists, to: Paths.smartListsFile)
    }

    func deleteSmartLists(at offsets: IndexSet) {
        smartLists.remove(atOffsets: offsets)
        Self.writeJSON(smartLists, to: Paths.smartListsFile)
    }

    /// Canciones que cumplen las reglas, ordenadas y limitadas
    func songs(for list: SmartList, playCounts: [String: Int], lastPlayed: [String: Date]) -> [Song] {
        let now = Date()
        let activeRules = list.rules.filter { !$0.field.needsValue || !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }

        func number(_ field: SmartField, _ song: Song) -> Double? {
            switch field {
            case .year: return song.year.map(Double.init)
            case .plays: return Double(playCounts[song.id] ?? 0)
            case .addedDays: return now.timeIntervalSince1970 / 86400 - (song.addedAt ?? song.modified) / 86400
            case .playedDays: return lastPlayed[song.id].map { now.timeIntervalSince($0) / 86400 }
            case .minutes: return song.duration / 60
            default: return nil
            }
        }

        func text(_ field: SmartField, _ song: Song) -> [String] {
            switch field {
            case .title: return [song.title]
            case .artist: return [song.artist] + splitArtists(song.artist)
            case .albumArtist:
                let raw = song.albumArtist ?? song.artist
                return [raw] + splitArtists(raw)
            case .album: return [song.album]
            case .genre:
                let g = song.genre ?? ""
                return [g] + ArtistSplitter.splitGenres(g)
            default: return []
            }
        }

        func matches(_ rule: SmartRule, _ song: Song) -> Bool {
            let q = rule.value.trimmingCharacters(in: .whitespaces)
            if rule.field == .favorite {
                let fav = favorites.contains(song.id)
                return rule.op == .isNot ? !fav : fav
            }
            if rule.field.isNumeric {
                guard let target = Double(q.replacingOccurrences(of: ",", with: ".")) else { return true }
                guard let n = number(rule.field, song) else {
                    // Nunca escuchada: cuenta como "hace muchísimo"
                    return rule.field == .playedDays && (rule.op == .greater || rule.op == .isNot)
                }
                switch rule.op {
                case .greater: return n > target
                case .less: return n < target
                case .is: return Int(n) == Int(target)
                case .isNot: return Int(n) != Int(target)
                default: return true
                }
            }
            let values = text(rule.field, song)
            let same = values.contains { $0.compare(q, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            let contains = values.contains { $0.localizedStandardContains(q) }
            switch rule.op {
            case .contains: return contains
            case .notContains: return !contains
            case .is: return same
            case .isNot: return !same
            default: return true
            }
        }

        var result = songs.filter { song in
            guard !activeRules.isEmpty else { return true }
            return list.matchAll
                ? activeRules.allSatisfy { matches($0, song) }
                : activeRules.contains { matches($0, song) }
        }

        switch list.sort {
        case .plays:
            result.sort { (playCounts[$0.id] ?? 0) > (playCounts[$1.id] ?? 0) }
        case .lastPlayed:
            result.sort { (lastPlayed[$0.id] ?? .distantPast) > (lastPlayed[$1.id] ?? .distantPast) }
        case .added:
            result.sort { ($0.addedAt ?? $0.modified) > ($1.addedAt ?? $1.modified) }
        case .title:
            break // ya vienen por título
        case .artist:
            result.sort { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .album:
            result = result.sortedForBrowsing()
        case .year:
            result.sort { ($0.year ?? 0) > ($1.year ?? 0) }
        case .random:
            result.shuffle()
        }
        if let limit = list.limit { result = Array(result.prefix(limit)) }
        return result
    }

    // MARK: - Singles

    func setHideSingles(_ value: Bool) {
        hideSingles = value
        UserDefaults.standard.set(value, forKey: "hideSingles")
        cacheVersion += 1
    }

    func setSinglesName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        singlesName = trimmed.isEmpty ? "Singles" : trimmed
        UserDefaults.standard.set(singlesName, forKey: "singlesName")
        cacheVersion += 1
    }

    func isSingle(_ song: Song) -> Bool {
        song.album.caseInsensitiveCompare(singlesName) == .orderedSame
    }

    var singles: [Song] { songs.filter { isSingle($0) } }

    /// Quita el "álbum" Singles si está activada la opción
    private func withoutSingles(_ albums: [Album]) -> [Album] {
        guard hideSingles else { return albums }
        return albums.filter { $0.name.caseInsensitiveCompare(singlesName) != .orderedSame }
    }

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
        _ = hideSingles
        _ = singlesName
        if let c = albumsCache, c.version == cacheVersion { return c.value }
        let value = withoutSingles(Self.buildAlbums(from: songs))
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
        _ = hideSingles
        _ = singlesName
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
                        albums: withoutSingles(Self.buildAlbums(from: list)))
        }
        // En "Artistas de álbum" solo quien tiene algún álbum (no solo singles)
        .filter { !albumArtists || !$0.albums.isEmpty }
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
                    SongGroup(id: "\(year)", title: year == 0 ? loc("Sin año") : "\(year)", songs: list.sortedForBrowsing())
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
        for i in offsets { try? FileManager.default.removeItem(at: Paths.playlistCover(for: playlists[i].id)) }
        playlists.remove(atOffsets: offsets)
        savePlaylists()
    }

    // MARK: - Fotos de playlist

    func playlistCover(for id: UUID) -> UIImage? {
        _ = coversVersion
        return UIImage(contentsOfFile: Paths.playlistCover(for: id).path)
    }

    func setPlaylistCover(_ data: Data, for id: UUID) {
        guard let image = UIImage(data: data) else { return }
        let side: CGFloat = 600
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Recorte cuadrado centrado
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        if let jpeg = square.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: Paths.playlistCover(for: id), options: .atomic)
            coversVersion += 1
        }
    }

    func removePlaylistCover(for id: UUID) {
        try? FileManager.default.removeItem(at: Paths.playlistCover(for: id))
        coversVersion += 1
    }

    func add(_ songIDs: [String], to id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        for songID in songIDs where !playlists[i].songIDs.contains(songID) {
            playlists[i].songIDs.append(songID)
        }
        // Que se ordene sola al añadir es de Plus; ordenarla cuando quieras, gratis
        if PlusStore.shared.isPlus { applySort(at: i) }
        savePlaylists()
    }

    /// Para ordenar por escuchas o por última vez (lo da la app al arrancar)
    @ObservationIgnored var playStats: () -> (counts: [String: Int], last: [String: Date]) = { ([:], [:]) }

    /// Si la playlist tiene un orden elegido, lo vuelve a aplicar (p. ej. tras añadir canciones)
    private func applySort(at i: Int) {
        guard let key = playlists[i].sort else { return }
        let parts = key.split(separator: ":")
        guard parts.count == 2, let sort = SongSort(rawValue: String(parts[0])) else { return }
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let current = playlists[i].songIDs.compactMap { byID[$0] }
        let missing = playlists[i].songIDs.filter { byID[$0] == nil }   // ocultas: se quedan al final
        let stats = playStats()
        let sorted = sort.sorted(current, ascending: parts[1] == "asc", playCounts: stats.counts, lastPlayed: stats.last)
        playlists[i].songIDs = sorted.map(\.id) + missing
    }

    /// Ordenar la playlist y recordar ese orden (nil = manual)
    func sortPlaylist(_ id: UUID, by sort: SongSort?, ascending: Bool) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].sort = sort.map { "\($0.rawValue):\(ascending ? "asc" : "desc")" }
        applySort(at: i)
        savePlaylists()
    }

    /// Cambiar el orden de las playlists en la Biblioteca
    func movePlaylists(from source: IndexSet, to destination: Int) {
        playlists.move(fromOffsets: source, toOffset: destination)
        savePlaylists()
    }

    func remove(_ songIDs: [String], from id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].songIDs.removeAll { songIDs.contains($0) }
        savePlaylists()
    }

    /// Orden a mano (al arrastrar): deja de seguir el orden automático
    func setSongs(_ newSongs: [Song], for id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].songIDs = newSongs.map(\.id)
        playlists[i].sort = nil
        savePlaylists()
    }

    // MARK: - Guardado

    private func saveLibrary() { Self.writeJSON(allSongs, to: Paths.libraryFile) }

    // MARK: - Excluir

    private static let excludedFile = Paths.support.appendingPathComponent("excluidas.json")

    private func applyExclusion() {
        songs = allSongs.filter { !excluded.contains($0.id) }
        cacheVersion += 1
    }

    func isExcluded(_ song: Song) -> Bool { excluded.contains(song.id) }

    /// Ocultar canciones o audios de toda la app (no se borran del iPhone)
    func setExcluded(_ ids: [String], _ hide: Bool) {
        for id in ids {
            if hide { excluded.insert(id) } else { excluded.remove(id) }
        }
        Self.writeJSON(Array(excluded), to: Self.excludedFile)
        applyExclusion()
    }

    var excludedSongs: [Song] { allSongs.filter { excluded.contains($0.id) } }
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
