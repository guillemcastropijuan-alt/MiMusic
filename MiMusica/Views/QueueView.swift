import SwiftUI

/// Cola de reproducción: lo que suena y lo que viene después.
/// Mantén pulsada una canción y arrástrala para cambiar el orden; desliza a la izquierda para quitarla.
struct QueueView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .inactive

    var body: some View {
        let upcoming = player.upcoming

        NavigationStack {
            List {
                if let current = player.current {
                    Section("Sonando") {
                        SongRow(song: current)
                    }
                }

                Section {
                    ForEach(Array(upcoming.enumerated()), id: \.offset) { offset, song in
                        Button { player.jumpToUpcoming(offset) } label: {
                            SongRow(song: song)
                        }
                        .buttonStyle(.plain)
                    }
                    .onMove { source, destination in
                        player.moveUpcoming(from: source, to: destination)
                    }
                    .onDelete { offsets in
                        player.removeUpcoming(at: offsets)
                    }
                } header: {
                    HStack {
                        Text("A continuación")
                        Spacer()
                        Text("\(upcoming.count) \(upcoming.count == 1 ? "canción" : "canciones")")
                    }
                } footer: {
                    if upcoming.isEmpty {
                        Text("No hay más canciones en la cola. Mantén pulsada cualquier canción y elige «Añadir a la cola».")
                    } else {
                        Text("Mantén pulsada una canción y arrástrala para moverla, o pulsa Ordenar.")
                    }
                }
            }
            .navigationTitle("Cola")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode.isEditing ? "Hecho" : "Ordenar") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .disabled(upcoming.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
            .environment(\.editMode, $editMode)
        }
        .presentationDragIndicator(.visible)
    }
}
