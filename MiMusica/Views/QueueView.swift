import SwiftUI

/// Pestaña Cola: toda la cola, con la canción que suena resaltada.
/// Mantén pulsada una canción y arrástrala para moverla; desliza a la izquierda para quitarla.
struct QueueView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @State private var editMode: EditMode = .inactive
    @State private var searchText = ""

    var body: some View {
        let queue = player.queue
        let currentIndex = player.index
        let filtering = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let visible: [(position: Int, song: Song)] = queue.enumerated()
            .map { (position: $0.offset, song: $0.element) }
            .filter { item in
                !filtering
                || item.song.title.localizedStandardContains(searchText)
                || item.song.artist.localizedStandardContains(searchText)
                || item.song.album.localizedStandardContains(searchText)
            }

        ScrollViewReader { proxy in
            List {
                if !queue.isEmpty {
                    HStack {
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                        }
                        Spacer()
                        VStack(spacing: 2) {
                            Text("\(currentIndex + 1) / \(queue.count)").font(.headline.monospacedDigit())
                            Label(player.remainingTime.mmss, systemImage: "timer")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            withAnimation { proxy.scrollTo(currentIndex, anchor: .center) }
                        } label: {
                            Image(systemName: "scope").font(.title2)
                        }
                    }
                    .buttonStyle(.borderless)
                    .listRowSeparator(.hidden)
                }

                ForEach(visible, id: \.position) { item in
                    let isCurrent = item.position == currentIndex
                    Button { player.jump(to: item.position) } label: {
                        SongRow(song: item.song)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(isCurrent ? Color.pink.opacity(0.15) : Color.clear)
                    .id(item.position)
                }
                .onMove { source, destination in
                    player.moveInQueue(from: source, to: destination)
                }
                .onDelete { offsets in
                    let positions = IndexSet(offsets.map { visible[$0].position })
                    player.removeFromQueue(at: positions)
                }
                .moveDisabled(filtering)
            }
            .listStyle(.plain)
            .environment(\.editMode, $editMode)
            .searchable(text: $searchText, prompt: "Buscar en esta cola")
            .onAppear {
                proxy.scrollTo(currentIndex, anchor: .center)
            }
        }
        .navigationTitle("Cola")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(editMode.isEditing ? "Hecho" : "Ordenar") {
                    withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                }
                .disabled(queue.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { player.stop() } label: {
                        Label("Vaciar cola", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(queue.isEmpty)
            }
        }
        .overlay {
            if queue.isEmpty {
                ContentUnavailableView {
                    Label("La cola está vacía", systemImage: "list.bullet")
                } description: {
                    Text("Toca una canción en Álbumes, Artistas o Listas para empezar.")
                } actions: {
                    Button("Ir a Álbumes") { router.tab = .albums }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}
