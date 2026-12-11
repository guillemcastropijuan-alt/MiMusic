import SwiftUI

struct SettingsView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats

    var body: some View {
        let fade = player.crossfadeSeconds

        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Fundido entre canciones")
                        Spacer()
                        Text(fade == 0 ? "Desactivado" : "\(Int(fade)) s")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: Binding(get: { fade }, set: { player.setCrossfade($0) }),
                           in: 0...12, step: 1)
                }
            } footer: {
                Text("Cuando una canción está acabando, va bajando de volumen mientras la siguiente empieza a sonar.")
            }

            Section {
                LabeledContent("Canciones", value: "\(library.songs.count)")
                LabeledContent("Escuchas registradas", value: "\(stats.events.count)")
                Button {
                    Task { await library.rescan(force: true) }
                } label: {
                    if library.isScanning {
                        HStack {
                            Text("Leyendo canciones…")
                            Spacer()
                            ProgressView()
                        }
                    } else {
                        Text("Volver a leer las etiquetas de todas las canciones")
                    }
                }
                .disabled(library.isScanning)
            } header: {
                Text("Biblioteca")
            } footer: {
                Text("Una canción cuenta como escuchada cuando oyes al menos la mitad (o 4 minutos si es muy larga).")
            }
        }
        .navigationTitle("Ajustes")
    }
}
