import SwiftUI
import ImageIO

/// Ajustes › Calidad: canciones agrupadas por calidad de sonido (kbps) y carátulas por
/// resolución, de peor a mejor, para ver rápido cuáles conviene volver a descargar
struct QualityView: View {
    @Environment(LibraryStore.self) private var library
    @State private var mode = 0
    @State private var audio: [Tier: [Song]] = [:]
    @State private var art: [Tier: [Song]] = [:]
    @State private var loading = true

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
                Section { HStack { ProgressView(); Text("Mirando canciones…").foregroundStyle(.secondary) } }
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
        let result = await Task.detached(priority: .userInitiated) { () -> ([Tier: [Song]], [Tier: [Song]]) in
            var a: [Tier: [Song]] = [:]
            var c: [Tier: [Song]] = [:]
            for s in songs {
                a[Self.audioTier(s), default: []].append(s)
                c[Self.artTier(s), default: []].append(s)
            }
            return (a, c)
        }.value
        audio = result.0
        art = result.1
        loading = false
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

    nonisolated private static func artTier(_ s: Song) -> Tier {
        let fm = FileManager.default
        if fm.fileExists(atPath: Paths.deletedArtworkMarker(for: s.id).path) { return .none }
        // La que se ve: la tuya, si no la de internet, si no la del archivo
        let file = [Paths.customArtworkFile(for: s.id), Paths.onlineArtworkFile(for: s.id), Paths.artworkFile(for: s.id)]
            .first { fm.fileExists(atPath: $0.path) } ?? Paths.artworkFile(for: s.id)
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return .none }
        let px = min(w, h)
        switch px {
        case ..<300: return .low
        case ..<600: return .medium
        case ..<1000: return .good
        default: return .high
        }
    }
}
