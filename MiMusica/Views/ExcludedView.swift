import SwiftUI

/// Ajustes › Excluir: audios que no quieres ver en la app (notas de voz, pruebas…).
/// No se borran del iPhone: solo dejan de salir en Álbumes, Artistas, Buscar, estadísticas…
struct ExcludedView: View {
    @Environment(LibraryStore.self) private var library
    @State private var showPicker = false

    var body: some View {
        List {
            Section {
                Button {
                    showPicker = true
                } label: {
                    Label("Ocultar canciones o audios", systemImage: "eye.slash")
                }
                .reportsScrollTop()
            } footer: {
                Text("Lo que ocultes no sale en ningún sitio de la app, pero no se borra. También puedes ocultar una canción desde su menú ⋯.")
            }

            if !library.excludedSongs.isEmpty {
                Section {
                    ForEach(library.excludedSongs) { song in
                        HStack {
                            SongRow(song: song)
                            Button("Mostrar") { library.setExcluded([song.id], false) }
                                .buttonStyle(.borderless)
                        }
                        .swipeActions {
                            Button("Mostrar") { library.setExcluded([song.id], false) }
                                .tint(.accentColor)
                        }
                    }
                } header: {
                    Text(verbatim: loc("Ocultas (%lld)", library.excludedSongs.count))
                }
            }
        }
        .navigationTitle("Excluir")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPicker) {
            SongPickerSheet(title: "Ocultar de la biblioteca", actionTitle: "Ocultar") { ids in
                library.setExcluded(ids, true)
            }
        }
        .swipeBackEnabled()
    }
}
