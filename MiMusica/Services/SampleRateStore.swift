import Foundation
import AVFoundation
import Observation

/// Frecuencia de muestreo (44,1 kHz, 48 kHz…) de cada canción.
/// Se mira leyendo solo la cabecera del archivo y se guarda para no repetirlo.
@MainActor
@Observable
final class SampleRateStore {
    static let shared = SampleRateStore()

    private struct Entry: Codable {
        let rate: Double
        let modified: Double
    }

    private(set) var isScanning = false
    private(set) var done = 0
    private(set) var total = 0
    /// Cambia cuando hay datos nuevos (para refrescar la vista)
    private(set) var version = 0

    @ObservationIgnored private var cache: [String: Entry] = [:]
    private static let file = Paths.support.appendingPathComponent("frecuencias.json")

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            cache = saved
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(cache) {
            try? data.write(to: Self.file, options: .atomic)
        }
    }

    func rate(for song: Song) -> Double? {
        guard let e = cache[song.id], e.modified == song.modified else { return nil }
        return e.rate
    }

    /// Lee las que faltan (en segundo plano)
    func scan(_ songs: [Song]) {
        guard !isScanning else { return }
        let pending = songs.filter { rate(for: $0) == nil }
        guard !pending.isEmpty else { return }
        isScanning = true
        done = 0
        total = pending.count
        let items = pending.map { ($0.id, $0.url, $0.modified) }
        Task {
            for chunk in stride(from: 0, to: items.count, by: 50).map({ Array(items[$0..<min($0 + 50, items.count)]) }) {
                let found = await Task.detached(priority: .utility) {
                    chunk.compactMap { item -> (String, Entry)? in
                        guard let f = try? AVAudioFile(forReading: item.1) else { return nil }
                        return (item.0, Entry(rate: f.fileFormat.sampleRate, modified: item.2))
                    }
                }.value
                for (id, e) in found { cache[id] = e }
                done += chunk.count
                version += 1
            }
            save()
            isScanning = false
        }
    }
}
