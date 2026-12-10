import AVFoundation
import UIKit

/// Lee título, artista, álbum, nº de pista, duración y carátula de un archivo
enum MetadataReader {
    static func read(_ file: Paths.AudioFile) async -> Song {
        let url = Paths.documents.appendingPathComponent(file.relativePath)
        let asset = AVURLAsset(url: url)

        var title = url.deletingPathExtension().lastPathComponent
        var artist: String?
        var album: String?
        var trackNumber: Int?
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
                case .commonKeyArtwork:
                    if artworkData == nil { artworkData = try? await item.load(.dataValue) }
                default:
                    break
                }
            }
        }

        if let items = try? await asset.load(.metadata) {
            for item in items where trackNumber == nil {
                guard let identifier = item.identifier else { continue }
                if identifier == .id3MetadataTrackNumber,
                   let s = try? await item.load(.stringValue) {
                    let first = s.split(separator: "/").first.map(String.init) ?? s
                    trackNumber = Int(first.trimmingCharacters(in: .whitespaces))
                } else if identifier == .iTunesMetadataTrackNumber,
                          let data = try? await item.load(.dataValue), data.count >= 4 {
                    let bytes = [UInt8](data)
                    let n = Int(bytes[2]) << 8 | Int(bytes[3])
                    if n > 0 { trackNumber = n }
                }
            }
        }

        // Carátula en miniatura guardada en disco
        let artURL = Paths.artworkFile(for: file.relativePath)
        try? FileManager.default.removeItem(at: artURL)
        var hasArtwork = false
        if let data = artworkData,
           let image = UIImage(data: data),
           let jpeg = resized(image, maxSide: 600).jpegData(compressionQuality: 0.85) {
            hasArtwork = (try? jpeg.write(to: artURL)) != nil
        }

        return Song(id: file.relativePath,
                    title: title,
                    artist: artist ?? "Artista desconocido",
                    album: album ?? "Álbum desconocido",
                    trackNumber: trackNumber,
                    duration: duration,
                    hasArtwork: hasArtwork,
                    fileSize: file.size,
                    modified: file.modified)
    }

    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1, maxSide / max(size.width, size.height))
        if scale >= 1 { return image }
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Caché en memoria de las carátulas
final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()
    private let cache = NSCache<NSString, UIImage>()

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
