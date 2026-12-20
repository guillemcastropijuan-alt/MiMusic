import Foundation
import AVFoundation

/// Escribe la letra DENTRO del archivo de audio (como Musicolet), para que viaje con la
/// canción a otra app u otro móvil:
/// - MP3: etiqueta ID3 «USLT» (si la letra va sincronizada, se guarda en formato LRC)
/// - M4A/AAC/ALAC: el campo de letra de iTunes (©lyr)
/// Siempre se escribe en una copia y luego se cambia por el original de golpe,
/// así un fallo a mitad nunca deja el archivo roto.
enum EmbeddedLyricsWriter {
    /// Ajuste: guardar la letra también en el archivo (activado por defecto)
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "embedLyrics") as? Bool ?? true
    }

    @discardableResult
    static func write(_ lyrics: String, to url: URL) async -> Bool {
        let text = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        switch url.pathExtension.lowercased() {
        case "mp3": return writeMP3(text, to: url)
        case "m4a", "aac", "alac", "mp4": return await writeM4A(text, to: url)
        default: return false
        }
    }

    // MARK: - MP3 (ID3v2)

    private static func writeMP3(_ text: String, to url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        var frames = Data()
        var version: UInt8 = 3
        var audioStart = 0

        if data.count >= 10, data.prefix(3) == Data("ID3".utf8) {
            version = data[3]
            let flags = data[5]
            guard version == 3 || version == 4 else { return false }
            // Con "unsynchronisation" el formato cambia byte a byte: mejor no tocarlo
            if flags & 0x80 != 0 { return false }
            let tagSize = syncsafe(data, 6)
            let hasFooter = flags & 0x10 != 0
            audioStart = 10 + tagSize + (hasFooter ? 10 : 0)
            guard audioStart <= data.count else { return false }
            var pos = 10
            if flags & 0x40 != 0 { // cabecera extendida
                let extSize = version == 4 ? syncsafe(data, pos) : bigEndian(data, pos) + 4
                pos += extSize
            }
            let end = 10 + tagSize
            // Copiamos todas las etiquetas menos la letra antigua
            while pos + 10 <= end {
                let idBytes = data[pos..<pos + 4]
                if idBytes.first == 0 { break } // relleno
                let size = version == 4 ? syncsafe(data, pos + 4) : bigEndian(data, pos + 4)
                let frameEnd = pos + 10 + size
                guard size >= 0, frameEnd <= end else { break }
                let id = String(decoding: idBytes, as: UTF8.self)
                if id != "USLT" { frames.append(data[pos..<frameEnd]) }
                pos = frameEnd
            }
        }

        // Nueva letra: UTF-16 con BOM, idioma "eng", sin descripción
        var body = Data([0x01])
        body.append(contentsOf: Array("eng".utf8))
        body.append(contentsOf: [0xFF, 0xFE, 0x00, 0x00])        // descripción vacía
        body.append(contentsOf: [0xFF, 0xFE])
        body.append(text.data(using: .utf16LittleEndian) ?? Data())
        var frame = Data("USLT".utf8)
        frame.append(version == 4 ? syncsafeBytes(body.count) : bigEndianBytes(body.count))
        frame.append(contentsOf: [0x00, 0x00])
        frame.append(body)
        frames.append(frame)

        let padding = Data(count: 1024)
        var tag = Data("ID3".utf8)
        tag.append(contentsOf: [version, 0x00, 0x00])
        tag.append(syncsafeBytes(frames.count + padding.count))
        tag.append(frames)
        tag.append(padding)

        var output = tag
        output.append(data[audioStart...])
        return replace(url, with: output)
    }

    private static func syncsafe(_ d: Data, _ i: Int) -> Int {
        let b = d.startIndex + i
        guard b + 3 < d.endIndex else { return 0 }
        return Int(d[b] & 0x7F) << 21 | Int(d[b + 1] & 0x7F) << 14 | Int(d[b + 2] & 0x7F) << 7 | Int(d[b + 3] & 0x7F)
    }

    private static func bigEndian(_ d: Data, _ i: Int) -> Int {
        let b = d.startIndex + i
        guard b + 3 < d.endIndex else { return 0 }
        return Int(d[b]) << 24 | Int(d[b + 1]) << 16 | Int(d[b + 2]) << 8 | Int(d[b + 3])
    }

    private static func syncsafeBytes(_ n: Int) -> Data {
        Data([UInt8((n >> 21) & 0x7F), UInt8((n >> 14) & 0x7F), UInt8((n >> 7) & 0x7F), UInt8(n & 0x7F)])
    }

    private static func bigEndianBytes(_ n: Int) -> Data {
        Data([UInt8((n >> 24) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)])
    }

    private static func replace(_ url: URL, with data: Data) -> Bool {
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).tmp")
        do {
            try data.write(to: temp)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
    }

    // MARK: - M4A (iTunes ©lyr)

    private static func writeM4A(_ text: String, to url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { return false }
        var metadata = (try? await asset.load(.metadata)) ?? []
        metadata.removeAll { $0.identifier == .iTunesMetadataLyrics }
        let item = AVMutableMetadataItem()
        item.identifier = .iTunesMetadataLyrics
        item.value = text as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        metadata.append(item)

        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).m4a")
        export.outputURL = temp
        export.outputFileType = .m4a
        export.metadata = metadata
        await export.export()
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
    }
}
