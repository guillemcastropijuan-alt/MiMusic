import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @State private var showImporter = false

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
            } header: {
                Text("Reproducción")
            } footer: {
                Text("Cuando una canción está acabando, va bajando de volumen mientras la siguiente empieza a sonar.")
            }

            Section {
                NavigationLink {
                    ArtistExceptionsView()
                } label: {
                    LabeledContent("Nombres que no se separan", value: "\(library.artistExceptions.count)")
                }
            } header: {
                Text("Artistas")
            } footer: {
                Text("Las colaboraciones («Bruno Mars, Anderson .Paak», «Ye feat. …») se separan en cada artista. Aquí pones los nombres que llevan coma o «&» y son un solo artista, como «Tyler, The Creator».")
            }

            Section {
                LabeledContent("Canciones", value: "\(library.songs.count)")
                LabeledContent("Escuchas registradas", value: "\(stats.events.count)")
                Button("Importar canciones desde Archivos") { showImporter = true }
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
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }
}

/// Lista editable de nombres de artista que no se deben separar
struct ArtistExceptionsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var newName = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Ej.: Tyler, The Creator", text: $newName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button("Añadir", action: add)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Escríbelo tal cual aparece en las etiquetas. No importa si usas mayúsculas o minúsculas.")
            }

            Section {
                ForEach(library.artistExceptions, id: \.self) { name in
                    Text(name)
                }
                .onDelete { offsets in
                    var list = library.artistExceptions
                    list.remove(atOffsets: offsets)
                    library.setArtistExceptions(list)
                }
            }

            Section {
                Button("Restaurar la lista original") {
                    library.setArtistExceptions(ArtistSplitter.defaultExceptions)
                }
            }
        }
        .navigationTitle("No separar")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var list = library.artistExceptions
        if !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            list.insert(name, at: 0)
            library.setArtistExceptions(list)
        }
        newName = ""
    }
}
