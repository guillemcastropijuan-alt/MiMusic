import Foundation
import Observation
import UIKit
import CryptoKit

/// Fotos de artistas: se guardan en el móvil. Si hay internet (y está activado)
/// se buscan solas en Deezer (gratis, sin cuenta); también puedes elegir una tú.
/// La búsqueda en Deezer solo está en la versión personal (ver OnlineImages).
@MainActor
@Observable
final class ArtistPhotoStore {
    static let shared = ArtistPhotoStore()

    /// Cambia cuando llega o se cambia una foto (para refrescar las vistas)
    private(set) var version = 0
    var autoDownload: Bool {
        didSet { UserDefaults.standard.set(autoDownload, forKey: "artistPhotosAuto") }
    }

    @ObservationIgnored private var memory: [String: UIImage] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    /// Artistas buscados sin resultado (no se vuelven a buscar solos)
    @ObservationIgnored private var notFound: Set<String>
    /// Artistas a los que quitaste la foto a mano
    @ObservationIgnored private var removed: Set<String>
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var working = false

    private static let folder: URL = {
        let url = Paths.support.appendingPathComponent("ArtistPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private init() {
        autoDownload = UserDefaults.standard.object(forKey: "artistPhotosAuto") as? Bool ?? true
        notFound = Set(UserDefaults.standard.stringArray(forKey: "artistPhotosNotFound") ?? [])
        removed = Set(UserDefaults.standard.stringArray(forKey: "artistPhotosRemoved") ?? [])
    }

    private static func key(_ name: String) -> String { Match.normalize(name) }

    private static func file(for name: String) -> URL {
        let digest = Insecure.SHA1.hash(data: Data(key(name).utf8))
        return folder.appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined() + ".jpg")
    }

    // MARK: - Leer

    func image(for name: String) -> UIImage? {
        _ = version
        let k = Self.key(name)
        if let img = memory[k] { return img }
        guard let img = UIImage(contentsOfFile: Self.file(for: name).path) else { return nil }
        memory[k] = img
        return img
    }

    /// Pide la foto si no la hay (solo si está activada la descarga automática)
    func request(_ name: String) {
        let k = Self.key(name)
        guard OnlineImages.available, autoDownload, !k.isEmpty, name != "Artista desconocido",
              memory[k] == nil, !inFlight.contains(k), !notFound.contains(k), !removed.contains(k),
              !FileManager.default.fileExists(atPath: Self.file(for: name).path) else { return }
        inFlight.insert(k)
        queue.append(name)
        if !working { Task { await work() } }
    }

    private func work() async {
        working = true
        while !queue.isEmpty {
            let name = queue.removeFirst()
            let k = Self.key(name)
            switch await Deezer.photo(for: name) {
            case .found(let data):
                save(data, for: name)
            case .notFound:
                notFound.insert(k)
                UserDefaults.standard.set(Array(notFound), forKey: "artistPhotosNotFound")
            case .networkError:
                break // sin internet: se volverá a intentar otro día
            }
            inFlight.remove(k)
            try? await Task.sleep(for: .milliseconds(150))
        }
        working = false
    }

    // MARK: - Cambiar a mano

    func setCustom(_ data: Data, for name: String) {
        removed.remove(Self.key(name))
        UserDefaults.standard.set(Array(removed), forKey: "artistPhotosRemoved")
        save(data, for: name)
    }

    func remove(for name: String) {
        let k = Self.key(name)
        try? FileManager.default.removeItem(at: Self.file(for: name))
        memory[k] = nil
        removed.insert(k)
        UserDefaults.standard.set(Array(removed), forKey: "artistPhotosRemoved")
        version += 1
    }

    /// Vuelve a buscarla en internet (aunque antes no se encontrara o la quitaras)
    func searchAgain(for name: String) {
        let k = Self.key(name)
        notFound.remove(k)
        removed.remove(k)
        UserDefaults.standard.set(Array(notFound), forKey: "artistPhotosNotFound")
        UserDefaults.standard.set(Array(removed), forKey: "artistPhotosRemoved")
        try? FileManager.default.removeItem(at: Self.file(for: name))
        memory[k] = nil
        version += 1
        let wasAuto = autoDownload
        autoDownload = true
        request(name)
        autoDownload = wasAuto
    }

    private func save(_ data: Data, for name: String) {
        guard let image = UIImage(data: data) else { return }
        let side: CGFloat = 500
        let scale = side / max(1, min(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }
        guard let jpeg = square.jpegData(compressionQuality: 0.85) else { return }
        try? jpeg.write(to: Self.file(for: name), options: .atomic)
        memory[Self.key(name)] = UIImage(data: jpeg)
        version += 1
    }
}

// MARK: - Deezer (API pública, gratis y sin cuenta)

enum Deezer {
    enum PhotoResult { case found(Data), notFound, networkError }

    private struct Response: Decodable { let data: [Artist] }
    private struct Artist: Decodable {
        let name: String
        let picture_xl: String?
        let nb_fan: Int?
    }

    static func photo(for name: String) async -> PhotoResult {
        #if PERSONAL
        var comps = URLComponents(string: "https://api.deezer.com/search/artist")
        comps?.queryItems = [URLQueryItem(name: "q", value: name), URLQueryItem(name: "limit", value: "10")]
        guard let url = comps?.url else { return .notFound }
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return .networkError }
        guard let result = try? JSONDecoder().decode(Response.self, from: data) else { return .notFound }

        // Solo nombres iguales (sin tildes ni mayúsculas); si hay varios, el más popular
        let target = Match.normalize(name)
        let candidates = result.data
            .filter { Match.normalize($0.name) == target }
            .sorted { ($0.nb_fan ?? 0) > ($1.nb_fan ?? 0) }
        // Deezer pone una silueta gris cuando no tiene foto: su enlace lleva "/artist//"
        guard let pic = candidates.first?.picture_xl, !pic.contains("/artist//"),
              let picURL = URL(string: pic) else { return .notFound }
        guard let (img, r2) = try? await URLSession.shared.data(from: picURL),
              (r2 as? HTTPURLResponse)?.statusCode == 200 else { return .networkError }
        return UIImage(data: img) == nil ? .notFound : .found(img)
        #else
        return .notFound
        #endif
    }
}
