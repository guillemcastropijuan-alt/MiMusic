import SwiftUI

/// Pestaña Cola: toda la cola, con la canción que suena resaltada.
/// Mantén pulsada una canción y arrástrala para moverla; desliza a la izquierda para quitarla.
struct QueueView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @State private var editMode: EditMode = .inactive
    @State private var searchText = ""
    @State private var showRename = false
    @State private var newName = ""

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
                if !player.queues.isEmpty {
                    // Selector de colas (como "3. Bruno Mars ⌄" en Musicolet)
                    HStack {
                        Menu {
                            ForEach(Array(player.queues.enumerated()), id: \.element.id) { i, record in
                                Button {
                                    player.switchToQueue(record.id)
                                } label: {
                                    let isActive = record.id == player.activeQueueID
                                    Text("\(i + 1). \(record.name)")
                                    Text(isActive ? "Sonando · \(queue.count) canciones" : "\(record.songIDs.count) canciones")
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(player.queues.count > 1
                                     ? "\(player.activeQueueNumber ?? 1). \(player.activeQueueName)"
                                     : player.activeQueueName)
                                    .font(.title3.bold())
                                    .lineLimit(1)
                                Image(systemName: "chevron.down").font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.primary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            if let id = player.activeQueueID { player.closeQueue(id) }
                        } label: {
                            Image(systemName: "xmark").font(.title3.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .listRowSeparator(.hidden)
                    .reportsScrollTop()
                }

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
                    .listRowBackground(isCurrent ? Color.brand.opacity(0.12) : Color.clear)
                    .contextMenu {
                        Button(role: .destructive) {
                            player.removeFromQueue(at: IndexSet(integer: item.position))
                        } label: {
                            Label("Quitar de la cola", systemImage: "minus.circle")
                        }
                    }
                    .id(item.position)
                }
                .onMove { source, destination in
                    player.moveInQueue(from: source, to: destination)
                }
                .onDelete(perform: deleteAction(visible))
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
                    Button {
                        newName = player.activeQueueName
                        showRename = true
                    } label: {
                        Label("Cambiar nombre", systemImage: "pencil")
                    }
                    Button(role: .destructive) { player.stop() } label: {
                        Label("Cerrar esta cola", systemImage: "xmark")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(queue.isEmpty)
            }
        }
        .alert("Nombre de la cola", isPresented: $showRename) {
            TextField("Nombre", text: $newName)
            Button("Guardar") {
                if let id = player.activeQueueID { player.renameQueue(id, to: newName) }
            }
            Button("Cancelar", role: .cancel) {}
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

    /// Borrar deslizando solo mientras ordenas (si no, deslizar cambia de pestaña)
    private func deleteAction(_ visible: [(position: Int, song: Song)]) -> ((IndexSet) -> Void)? {
        guard editMode.isEditing else { return nil }
        return { offsets in
            let positions = IndexSet(offsets.map { visible[$0].position })
            player.removeFromQueue(at: positions)
        }
    }
}
