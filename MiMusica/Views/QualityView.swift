import SwiftUI
import ImageIO
import AVFoundation

/// Ajustes › Calidad: canciones agrupadas por calidad de sonido (kbps) y carátulas por
/// resolución, de peor a mejor, para ver rápido cuáles conviene volver a descargar
struct QualityView: View {
    @Environment(LibraryStore.self) private var library
    @State private var mode = 0
    @State private var audio: [Tier: [Song]] = [:]
    @State private var art: [Tier: [Song]] = [:]
    @State private var loading = true
    @State private var checked = 0
    @State private var upgrading: (done: Int, total: Int)?
    @State private var upgradeResult: String?

    enum Tier: Int, CaseIterable, Identifiable {
        case none, low, medium, good, high, lossless
        var id: Int { rawValue }
    }

    var body: some View {
        List {
            Section {
                Picker("Qué mirar", selection: $mode) {
                    Text("Sonido").tag(0)
                    Text("Carátulas").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if loading {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(checked), total: Double(max(library.songs.count, 1)))
                        Text("Mirando canciones… \(checked) de \(library.songs.count)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else {
                Section {
                    // De peor a mejor: lo que hay que revisar sale primero
                    ForEach(tiers, id: \.self) { tier in
                        let songs = (mode == 0 ? audio : art)[tier] ?? []
                        if !songs.isEmpty {
                            NavigationLink {
                                SongListView(title: label(tier), songs: songs)
                            } label: {
                                HStack(spacing: 12) {
                                    Circle().fill(color(tier)).frame(width: 10, height: 10)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: label(tier))
                                        Text(verbatim: detail(tier)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(songs.count)").foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                    }
                } footer: {
                    Text(verbatim: mode == 0
                         ? loc("Calidad estimada por los kbps del archivo (tamaño ÷ duración). Por debajo de 128 kbps se nota peor; 320 kbps o sin pérdida (FLAC, ALAC, WAV) es lo mejor.")
                         : loc("Resolución de la carátula. Por debajo de 300 px se ve borrosa en la pantalla de Sonando; a partir de 600 px se ve bien."))
                }
                if mode == 1, OnlineImages.available {
                    let low = (art[.low] ?? []) + (art[.medium] ?? [])
                    if !low.isEmpty || upgradeResult != nil {
                        Section {
                            if let upgrading {
                                VStack(alignment: .leading, spacing: 6) {
                                    ProgressView(value: Double(upgrading.done), total: Double(max(upgrading.total, 1)))
                                    Text("Buscando… \(upgrading.done) de \(upgrading.total)")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            } else if !low.isEmpty {
                                Button {
                                    Task { await upgrade(low) }
                                } label: {
                                    Label("Mejorar las carátulas de baja calidad", systemImage: "wand.and.sparkles")
                                }
                            }
                            if let upgradeResult {
                                Text(verbatim: upgradeResult).font(.footnote).foregroundStyle(.secondary)
                            }
                        } footer: {
                            Text("Busca en internet la misma carátula que ya tienen, pero en grande (1000 px), y solo la cambia si es igual. Si no la encuentra, deja la que hay.")
                        }
                    }
                }
            }
        }
        .navigationTitle("Calidad")
        .navigationBarTitleDisplayMode(.inline)
        .swipeBackEnabled()
        .task { await analyze() }
    }

    private var tiers: [Tier] {
        mode == 0 ? [.low, .medium, .good, .high, .lossless] : [.none, .low, .medium, .good, .high]
    }

    private func label(_ t: Tier) -> String {
        switch t {
        case .none: return loc("Sin carátula")
        case .low: return loc("Baja")
        case .medium: return loc("Media")
        case .good: return loc("Buena")
        case .high: return loc("Alta")
        case .lossless: return loc("Sin pérdida")
        }
    }

    private func detail(_ t: Tier) -> String {
        if mode == 0 {
            switch t {
            case .low: return loc("Menos de 128 kbps")
            case .medium: return "128 – 191 kbps"
            case .good: return "192 – 255 kbps"
            case .high: return loc("256 kbps o más")
            case .lossless: return "FLAC · ALAC · WAV"
            case .none: return ""
            }
        }
        switch t {
        case .none: return loc("No tienen imagen")
        case .low: return loc("Menos de 300 px")
        case .medium: return "300 – 599 px"
        case .good: return "600 – 999 px"
        case .high: return loc("1000 px o más")
        case .lossless: return ""
        }
    }

    private func color(_ t: Tier) -> Color {
        switch t {
        case .none, .low: return .red
        case .medium: return .orange
        case .good: return .yellow
        case .high: return .green
        case .lossless: return .mint
        }
    }

    private func analyze() async {
        let songs = library.songs
        var a: [Tier: [Song]] = [:]
        var c: [Tier: [Song]] = [:]
        checked = 0
        for chunk in stride(from: 0, to: songs.count, by: 40).map({ Array(songs[$0..<min($0 + 40, songs.count)]) }) {
            let part = await Task.detached(priority: .userInitiated) { () -> [(Song, Tier, Tier)] in
                var out: [(Song, Tier, Tier)] = []
                for s in chunk { out.append((s, Self.audioTier(s), await Self.artTier(s))) }
                return out
            }.value
            for (s, at, ct) in part {
                a[at, default: []].append(s)
                c[ct, default: []].append(s)
            }
            checked += chunk.count
        }
        audio = a
        art = c
        loading = false
    }

    /// Mejora las carátulas de baja calidad, álbum por álbum
    private func upgrade(_ songs: [Song]) async {
        let groups = Dictionary(grouping: songs) { "\($0.album)|\($0.albumArtist ?? $0.artist)" }.values.map { $0 }
        upgrading = (0, groups.count)
        upgradeResult = nil
        var improved = 0
        for (i, g) in groups.enumerated() {
            improved += await OnlineFiller.shared.upgradeArtwork(for: g, library: library)
            upgrading = (i + 1, groups.count)
        }
        upgrading = nil
        upgradeResult = loc("Mejoradas %lld de %lld canciones.", improved, songs.count)
        loading = true
        await analyze()
    }

    nonisolated private static func audioTier(_ s: Song) -> Tier {
        let ext = s.url.pathExtension.lowercased()
        if ["flac", "wav", "aiff", "aif", "alac"].contains(ext) { return .lossless }
        let bytes = (try? s.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard s.duration > 1, bytes > 0 else { return .medium }
        let kbps = Double(bytes) * 8 / s.duration / 1000
        if ext == "m4a" && kbps > 600 { return .lossless } // ALAC dentro de .m4a
        switch kbps {
        case ..<128: return .low
        case ..<192: return .medium
        case ..<256: return .good
        default: return .high
        }
    }

    /// Resolución de la carátula de verdad (la guardada para la app es una miniatura)
    nonisolated private static func artTier(_ s: Song) async -> Tier {
        let fm = FileManager.default
        if fm.fileExists(atPath: Paths.deletedArtworkMarker(for: s.id).path) || !s.hasArtwork { return .none }
        var px: Int?
        // La que has puesto tú manda; luego la que va dentro del archivo; luego la de internet
        let custom = Paths.customArtworkFile(for: s.id)
        if fm.fileExists(atPath: custom.path) { px = pixels(of: custom) }
        if px == nil {
            let asset = AVURLAsset(url: s.url)
            if let items = try? await asset.load(.commonMetadata),
               let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first,
               let data = try? await item.load(.dataValue),
               let src = CGImageSourceCreateWithData(data as CFData, nil) {
                px = pixels(src)
            }
        }
        if px == nil {
            let online = Paths.onlineArtworkFile(for: s.id)
            if fm.fileExists(atPath: online.path) { px = pixels(of: online) }
        }
        guard let px else { return .none }
        switch px {
        case ..<300: return .low
        case ..<600: return .medium
        case ..<1000: return .good
        default: return .high
        }
    }

    nonisolated private static func pixels(of url: URL) -> Int? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { pixels($0) }
    }

    nonisolated private static func pixels(_ src: CGImageSource) -> Int? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return min(w, h)
    }
}
