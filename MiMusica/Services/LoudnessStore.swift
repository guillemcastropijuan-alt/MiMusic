import AVFoundation
import Accelerate

/// Igualar volumen: mide lo fuerte que suena cada canción (una vez) y guarda
/// cuántos decibelios hay que subirla o bajarla para que todas suenen parecido.
final class LoudnessStore: @unchecked Sendable {
    static let shared = LoudnessStore()

    /// Volumen de referencia (dB del 95 % de los tramos más fuertes)
    private static let target: Double = -14
    private let lock = NSLock()
    private var gains: [String: Float] = [:]
    private var inFlight = Set<String>()
    private var url: URL { Paths.support.appendingPathComponent("volumen.json") }

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: Float].self, from: data) {
            gains = saved
        }
    }

    func gain(for songID: String) -> Float? {
        lock.lock(); defer { lock.unlock() }
        return gains[songID]
    }

    var analyzedCount: Int {
        lock.lock(); defer { lock.unlock() }
        return gains.count
    }

    /// Mide una canción en segundo plano (si no está medida ya)
    func analyze(songID: String, url fileURL: URL) async {
        lock.lock()
        let skip = gains[songID] != nil || inFlight.contains(songID)
        if !skip { inFlight.insert(songID) }
        lock.unlock()
        guard !skip else { return }

        let gain = await Task.detached(priority: .utility) { Self.measure(fileURL) }.value

        lock.lock()
        inFlight.remove(songID)
        if let gain { gains[songID] = gain }
        let snapshot = gains
        lock.unlock()
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Ganancia en dB para llevar la canción al volumen de referencia
    static func measure(_ url: URL) -> Float? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let channels = Int(format.channelCount)
        let blockSize = max(1, Int(format.sampleRate * 0.05)) // tramos de 50 ms
        let capacity = AVAudioFrameCount(blockSize * 200)
        guard channels > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }

        var blockLevels: [Float] = []
        // Si el archivo da un error del sistema, se deja sin medir (en vez de cerrar la app)
        let ok = (try? ExceptionCatcher.catchException {
        while file.framePosition < file.length {
            do { try file.read(into: buffer, frameCount: capacity) } catch { break }
            let n = Int(buffer.frameLength)
            guard n > 0, let data = buffer.floatChannelData else { break }
            var start = 0
            while start + blockSize <= n {
                var total: Float = 0
                for ch in 0..<channels {
                    var sumSquares: Float = 0
                    vDSP_svesq(data[ch] + start, 1, &sumSquares, vDSP_Length(blockSize))
                    total += sumSquares
                }
                let meanSquare = total / Float(blockSize * channels)
                if meanSquare > 1e-9 { blockLevels.append(10 * log10(meanSquare)) }
                start += blockSize
            }
        }
        }) != nil
        guard ok, blockLevels.count > 20 else { return nil }
        blockLevels.sort()
        let loud = Double(blockLevels[Int(Double(blockLevels.count - 1) * 0.95)])
        let gain = target - loud
        return Float(max(-15, min(6, gain)))
    }
}
