import AVFoundation
import ImageIO
import UIKit

/// Lee título, artista, álbum, pista, año, género, letra, duración y carátula de un archivo
enum MetadataReader {
    /// Súbelo cuando se lean datos nuevos: obliga a releer las canciones ya guardadas
    static let version = 4

    static func read(_ file: Paths.AudioFile) async -> Song {
        let url = Paths.documents.appendingPathComponent(file.relativePath)
        let asset = AVURLAsset(url: url)

        var title = url.deletingPathExtension().lastPathComponent
        var artist: String?
        var albumArtist: String?
        var album: String?
        var trackNumber: Int?
        var discNumber: Int?
        var year: Int?
        var genre: String?
        var hasEmbeddedLyrics = false
        var artworkData: Data?
        var duration: Double = 0

        if let time = try? await asset.load(.duration), time.seconds.isFinite {
            duration = time.seconds
        }

        if let items = try? await asset.load(.commonMetadata) {
            for item in items {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { title = v }
                case .commonKeyArtist:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { artist = v }
                case .commonKeyAlbumName:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { album = v }
                case .commonKeyCreationDate:
                    if year == nil, let v = try? await item.load(.stringValue) { year = parseYear(v) }
                case .commonKeyArtwork:
                    if artworkData == nil { artworkData = try? await item.load(.dataValue) }
                default:
                    break
                }
            }
        }

        if let items = try? await asset.load(.metadata) {
            for item in items {
                guard let identifier = item.identifier else { continue }
                switch identifier {
                case .id3MetadataTrackNumber:
                    if trackNumber == nil, let s = try? await item.load(.stringValue) {
                        let first = s.split(separator: "/").first.map(String.init) ?? s
                        trackNumber = Int(first.trimmingCharacters(in: .whitespaces))
                    }
                case .iTunesMetadataTrackNumber:
                    if trackNumber == nil, let data = try? await item.load(.dataValue), data.count >= 4 {
                        let bytes = [UInt8](data)
                        let n = Int(bytes[2]) << 8 | Int(bytes[3])
                        if n > 0 { trackNumber = n }
                    }
                case .id3MetadataPartOfASet:
                    // "1/2" → disco 1
                    if discNumber == nil, let s = try? await item.load(.stringValue) {
                        let first = s.split(separator: "/").first.map(String.init) ?? s
                        discNumber = Int(first.trimmingCharacters(in: .whitespaces))
                    }
                case .iTunesMetadataDiscNumber:
                    if discNumber == nil, let data = try? await item.load(.dataValue), data.count >= 4 {
                        let bytes = [UInt8](data)
                        let n = Int(bytes[2]) << 8 | Int(bytes[3])
                        if n > 0 { discNumber = n }
                    }
                case .id3MetadataBand, .iTunesMetadataAlbumArtist:
                    if albumArtist == nil, let s = try? await item.load(.stringValue),
                       !s.trimmingCharacters(in: .whitespaces).isEmpty {
                        albumArtist = s.trimmingCharacters(in: .whitespaces)
                    }
                case .id3MetadataContentType, .iTunesMetadataUserGenre:
                    if genre == nil, let s = try? await item.load(.stringValue) {
                        genre = GenreNames.clean(s)
                    }
                case .iTunesMetadataPredefinedGenre:
                    if genre == nil, let data = try? await item.load(.dataValue), data.count >= 2 {
                        let bytes = [UInt8](data)
                        genre = GenreNames.id3((Int(bytes[0]) << 8 | Int(bytes[1])) - 1)
                    }
                case .id3MetadataYear, .id3MetadataRecordingTime, .id3MetadataReleaseTime,
                     .iTunesMetadataReleaseDate, .commonIdentifierCreationDate:
                    if year == nil, let s = try? await item.load(.stringValue) { year = parseYear(s) }
                case .id3MetadataUnsynchronizedLyric, .iTunesMetadataLyrics:
                    if !hasEmbeddedLyrics, let s = try? await item.load(.stringValue),
                       !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        hasEmbeddedLyrics = true
                    }
                default:
                    break
                }
            }
        }

        let lrcURL = url.deletingPathExtension().appendingPathExtension("lrc")
        let hasLyrics = hasEmbeddedLyrics || FileManager.default.fileExists(atPath: lrcURL.path)

        // Carátula en miniatura guardada en disco
        let artURL = Paths.artworkFile(for: file.relativePath)
        try? FileManager.default.removeItem(at: artURL)
        var hasArtwork = false
        let custom = Paths.customArtworkFile(for: file.relativePath)
        let deletedArt = FileManager.default.fileExists(atPath: Paths.deletedArtworkMarker(for: file.relativePath).path)
        if deletedArt {
            // La borraste: ni la del archivo ni la de internet
            artworkData = nil
        } else if FileManager.default.fileExists(atPath: custom.path) {
            // La que has elegido tú manda sobre la del archivo
            hasArtwork = (try? FileManager.default.copyItem(at: custom, to: artURL)) != nil
            artworkData = nil
        }
        if !hasArtwork, let data = artworkData {
            hasArtwork = autoreleasepool {
                guard let jpeg = thumbnailJPEG(from: data, maxSide: 500) else { return false }
                return (try? jpeg.write(to: artURL)) != nil
            }
        }
        artworkData = nil
        // Sin carátula en el archivo: usa la descargada de internet, si la hay
        if !hasArtwork && !deletedArt {
            let online = Paths.onlineArtworkFile(for: file.relativePath)
            if FileManager.default.fileExists(atPath: online.path) {
                hasArtwork = (try? FileManager.default.copyItem(at: online, to: artURL)) != nil
            }
        }

        return Song(id: file.relativePath,
                    title: title,
                    artist: artist ?? "Artista desconocido",
                    albumArtist: albumArtist,
                    album: album ?? "Álbum desconocido",
                    trackNumber: trackNumber,
                    discNumber: discNumber,
                    year: year,
                    genre: genre,
                    hasLyrics: hasLyrics,
                    duration: duration,
                    hasArtwork: hasArtwork,
                    fileSize: file.size,
                    modified: file.modified,
                    addedAt: nil,
                    metadataVersion: version)
    }

    /// Lee la letra incrustada en el archivo (ID3 USLT o ©lyr de iTunes)
    static func embeddedLyrics(for url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }
        for item in items {
            guard let identifier = item.identifier,
                  identifier == .id3MetadataUnsynchronizedLyric || identifier == .iTunesMetadataLyrics,
                  let s = try? await item.load(.stringValue),
                  !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            return s
        }
        return nil
    }

    /// "2019-05-03" -> 2019
    static func parseYear(_ s: String) -> Int? {
        var digits = ""
        for ch in s {
            if ch.isASCII && ch.isNumber {
                digits.append(ch)
                if digits.count == 4 { break }
            } else {
                digits = ""
            }
        }
        guard digits.count == 4, let y = Int(digits), (1900...2100).contains(y) else { return nil }
        return y
    }

    /// Reduce la carátula sin descomprimir la imagen entera en memoria
    private static func thumbnailJPEG(from data: Data, maxSide: Int) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return nil }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85)
    }
}

/// Géneros estándar de ID3 (algunos archivos guardan "(17)" en vez de "Rock")
enum GenreNames {
    static let list = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal",
        "New Age", "Oldies", "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial",
        "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal", "Jazz+Funk",
        "Fusion", "Trance", "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip", "Gospel", "Noise",
        "Alternative Rock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop", "Instrumental Rock", "Ethnic", "Gothic",
        "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk", "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta",
        "Top 40", "Christian Rap", "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes",
        "Trailer", "Lo-Fi", "Tribal", "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll", "Hard Rock"
    ]

    static func id3(_ index: Int) -> String? {
        list.indices.contains(index) ? list[index] : nil
    }

    static func clean(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // "(17)Rock" -> "Rock"   "(17)" -> "Rock"
        if s.hasPrefix("("), let close = s.firstIndex(of: ")") {
            let inner = String(s[s.index(after: s.startIndex)..<close])
            let rest = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty {
                s = rest
            } else if let n = Int(inner), let name = id3(n) {
                s = name
            }
        } else if let n = Int(s), let name = id3(n) {
            s = name
        }
        return s.isEmpty ? nil : s
    }
}

/// Caché en memoria de las carátulas
final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()
    private let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    func image(for song: Song) -> UIImage? {
        guard song.hasArtwork else { return nil }
        let key = song.id as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = UIImage(contentsOfFile: Paths.artworkFile(for: song.id).path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func remove(_ songID: String) {
        cache.removeObject(forKey: songID as NSString)
    }
}
