import SwiftUI

/// Ajustes › Frecuencia de las canciones: agrupa la biblioteca por 44,1 kHz, 48 kHz, etc.
struct SampleRateView: View {
    @Environment(LibraryStore.self) private var library
    @State private var store = SampleRateStore.shared

    private struct Group: Identifiable {
        let rate: Double
        let songs: [Song]
        var id: Double { rate }
    }

    private var groups: [Group] {
        _ = store.version
        var byRate: [Double: [Song]] = [:]
        for s in library.songs {
            if let r = store.rate(for: s) { byRate[r, default: []].append(s) }
        }
        return byRate
            .map { Group(rate: $0.key, songs: $0.value.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) }
            .sorted { $0.songs.count > $1.songs.count }
    }

    var body: some View {
        List {
            if store.isScanning {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(store.done), total: Double(max(store.total, 1)))
                        Text("Mirando canciones… \(store.done) de \(store.total)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                ForEach(groups) { g in
                    NavigationLink {
                        SongListView(title: Self.label(g.rate), songs: g.songs)
                    } label: {
                        HStack {
                            Text(Self.label(g.rate))
                            if g.rate != 44_100 {
                                Text("poco habitual")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Text("\(g.songs.count)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .reportsScrollTop()
            } footer: {
                Text("La mayoría de la música está a 44,1 kHz. Las de otra frecuencia (sobre todo 48 kHz, típica de vídeos de YouTube) ahora deberían sonar bien, pero si alguna se salta, son las primeras que conviene volver a descargar.")
            }
        }
        .navigationTitle("Frecuencia de las canciones")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.scan(library.songs) }
        .swipeBackEnabled()
    }

    static func label(_ rate: Double) -> String {
        let khz = rate / 1000
        let text = khz == khz.rounded() ? String(Int(khz)) : String(format: "%.1f", khz).replacingOccurrences(of: ".", with: ",")
        return "\(text) kHz"
    }
}
