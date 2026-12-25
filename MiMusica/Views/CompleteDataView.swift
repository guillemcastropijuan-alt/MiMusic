import SwiftUI

/// Ajustes › Completar con internet: rellena letras, año, género, nº de pista y carátulas que falten
struct CompleteDataView: View {
    @Environment(LibraryStore.self) private var library
    @State private var filler = OnlineFiller.shared
    @State private var missing = OnlineFiller.Missing()
    @State private var photos = ArtistPhotoStore.shared

    var body: some View {
        @Bindable var filler = filler

        @Bindable var photos = photos

        Form {
            if OnlineImages.available {
                Section {
                    Toggle(isOn: $photos.autoDownload) {
                        SettingLabel(title: "Fotos de artistas", icon: "person.crop.circle.fill", color: .indigo)
                    }
                } footer: {
                    Text("Busca la foto de cada artista en Deezer cuando lo ves en Artistas (si hay internet). Si sale una equivocada, en la página del artista puedes elegir otra o quitarla.")
                }
            }

            Section {
                if OnlineLyrics.bulk {
                    row("Letras", icon: "quote.bubble.fill", color: .pink,
                        count: missing.lyrics, isOn: $filler.options.lyrics)
                }
                row("Año", icon: "calendar", color: .orange,
                    count: missing.year, isOn: $filler.options.year)
                    .reportsScrollTop()
                row("Género", icon: "guitars.fill", color: .purple,
                    count: missing.genre, isOn: $filler.options.genre)
                row("Nº de pista", icon: "number", color: .blue,
                    count: missing.track, isOn: $filler.options.track)
                if OnlineImages.available {
                    row("Carátula", icon: "photo.fill", color: .green,
                        count: missing.artwork, isOn: $filler.options.artwork)
                }
            } header: {
                Text("Qué buscar")
            } footer: {
                Text("El número indica cuántas canciones no lo tienen. Solo se rellena lo que falta: nunca se cambia lo que ya tienes. Si algo sale mal, lo puedes corregir en «Editar etiquetas».")
            }

            Section {
                Toggle("Reintentar las no encontradas", isOn: $filler.options.retryNotFound)
            } footer: {
                Text("Por defecto se saltan las canciones que ya se buscaron otra vez sin éxito, para que vaya más rápido.")
            }
            .disabled(filler.isRunning)

            Section {
                if filler.isRunning {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: Double(filler.done), total: Double(max(filler.total, 1)))
                        HStack {
                            Text(filler.current).lineLimit(1)
                            Spacer()
                            Text("\(filler.done) de \(filler.total)").monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    Button("Detener", role: .destructive) { filler.stop() }
                } else {
                    Button {
                        filler.start(library: library)
                    } label: {
                        Label("Buscar ahora", systemImage: "arrow.down.circle.fill")
                    }
                    .disabled(!anythingSelected)
                }
            } footer: {
                if filler.offline {
                    Text("No hay conexión a internet. Prueba cuando estés conectado.")
                        .foregroundStyle(.red)
                } else if filler.isRunning {
                    Text("Deja la app abierta mientras busca. Con muchos álbumes puede tardar un rato (iTunes solo deja unas 20 consultas por minuto).")
                } else if filler.finished {
                    Text(summaryText)
                } else if OnlineLyrics.bulk {
                    Text("Datos de iTunes y letras de LRCLIB: gratis, sin cuenta y sin anuncios. Sin internet la app funciona igual.")
                } else {
                    Text("Datos de iTunes: gratis, sin cuenta y sin anuncios. Las letras se buscan en cada canción.")
                }
            }
        }
        .navigationTitle("Completar con internet")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: filler.isRunning) { _, running in
            if !running { refresh() }
        }
        .onChange(of: library.songs.count) { _, _ in refresh() }
        .swipeBackEnabled()
    }

    private var anythingSelected: Bool {
        let o = filler.options
        return (OnlineLyrics.bulk && o.lyrics) || o.year || o.genre || o.track || (OnlineImages.available && o.artwork)
    }

    private var summaryText: String {
        let r = filler.results
        guard r.total > 0 else { return loc("Terminado. No se ha encontrado nada nuevo.") }
        var parts: [String] = []
        if r.lyrics > 0 { parts.append(loc("%lld letras", r.lyrics)) }
        if r.year > 0 { parts.append(loc("%lld años", r.year)) }
        if r.genre > 0 { parts.append(loc("%lld géneros", r.genre)) }
        if r.track > 0 { parts.append(loc("%lld nº de pista", r.track)) }
        if r.artwork > 0 { parts.append(loc("%lld carátulas", r.artwork)) }
        return loc("Terminado. Añadido: ") + parts.joined(separator: ", ") + "."
    }

    private func refresh() {
        missing = filler.missing(in: library.songs)
    }

    private func row(_ title: String, icon: String, color: Color, count: Int, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack {
                SettingLabel(title: title, icon: icon, color: color)
                Spacer()
                Text(verbatim: count == 0 ? loc("Completo") : "\(count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .disabled(filler.isRunning)
    }
}
