import SwiftUI

/// Pestaña Cola: toda la cola, con la canción que suena resaltada.
/// Mantén pulsada una canción y arrástrala para moverla; desliza a la izquierda para quitarla.
struct QueueView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router
    @Environment(LibraryStore.self) private var library
    @State private var editMode: EditMode = .inactive
    @State private var searchText = ""
    @State private var showRename = false
    @State private var newName = ""
    @State private var songForPlaylist: Song?
    @State private var openAlbumID: String?
    @State private var openArtistID: String?
    /// Cola que estás mirando sin que suene (nil = la que suena)
    @State private var viewedQueueID: UUID?

    private var viewedRecord: QueueRecord? {
        guard let id = viewedQueueID, id != player.activeQueueID else { return nil }
        return player.queues.first { $0.id == id }
    }

    private var headerTitle: String {
        if let record = viewedRecord, let i = player.queues.firstIndex(where: { $0.id == record.id }) {
            return "\(i + 1). \(record.name)"
        }
        return "\(player.activeQueueNumber ?? 1). \(player.activeQueueName)"
    }

    @Environment(\.skin) private var skin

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
                    // Selector de colas: la app recuerda las 10 últimas y eliges cuál escuchar.
                    // Con una sola cola es solo el título (sin desplegable).
                    HStack {
                        if player.queues.count > 1 {
                            Menu {
                                Section("Últimas colas") {
                                    ForEach(Array(player.queues.enumerated()), id: \.element.id) { i, record in
                                        Button {
                                            // Solo se muestra; cambia de verdad al tocar una canción
                                            viewedQueueID = record.id == player.activeQueueID ? nil : record.id
                                        } label: {
                                            let isActive = record.id == player.activeQueueID
                                            Text("\(i + 1). \(record.name)")
                                            Text(verbatim: isActive ? loc("Sonando · %lld canciones", queue.count) : loc("%lld canciones", record.songIDs.count))
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(verbatim: headerTitle)
                                        .font(.title3.bold())
                                        .lineLimit(1)
                                    Image(systemName: "chevron.down").font(.subheadline.weight(.bold))
                                }
                                .foregroundStyle(.primary)
                            }
                        } else {
                            Text(player.activeQueueName)
                                .font(.title3.bold())
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                    .listRowSeparator(.hidden)
                    .reportsScrollTop()
                }

                if let record = viewedRecord {
                    // Mirando otra cola: se ve sin tocar lo que suena
                    let byID = Dictionary(library.allSongs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    let songs = record.songIDs.compactMap { byID[$0] }
                    HStack {
                        Text(verbatim: loc("%lld canciones", songs.count) + " · " + loc("No está sonando"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Volver a la que suena") { viewedQueueID = nil }
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .listRowSeparator(.hidden)
                    ForEach(Array(songs.enumerated()), id: \.offset) { position, song in
                        QueueRow(song: song, isCurrent: false, showHandle: false,
                                 onTap: {
                                     player.switchToQueue(record.id)
                                     player.jump(to: position)
                                     viewedQueueID = nil
                                 }) {
                            EmptyView()
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }

                if viewedRecord == nil && !queue.isEmpty && skin != .original && skin != .musicolet,
                   let song = player.current {
                    // Sonando ahora, en grande (Spotify / Apple Music / Vinilo)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sonando ahora").font(.headline)
                        HStack(spacing: 12) {
                            if skin == .vinyl {
                                SpinningDisc(song: song, size: 60, spinning: player.isPlaying)
                            } else {
                                ArtworkView(song: song, size: 60, cornerRadius: skin == .spotify ? 3 : 8)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title).font(.body.weight(.semibold)).foregroundStyle(skin == .spotify ? Color.green : Color.primary).lineLimit(1)
                                Text(song.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Button { player.togglePlayPause() } label: {
                                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title3)
                                    .foregroundStyle(skin == .spotify ? Color.black : Color.white)
                                    .frame(width: 44, height: 44)
                                    .background(Circle().fill(skin == .spotify ? AnyShapeStyle(Color.green) : AnyShapeStyle(.tint)))
                            }
                            Button {
                                withAnimation { proxy.scrollTo(currentIndex, anchor: .center) }
                            } label: {
                                Image(systemName: "scope").font(.title3).foregroundStyle(.secondary).frame(width: 36, height: 44)
                            }
                        }
                        HStack {
                            Text("A continuación").font(.headline)
                            Spacer()
                            Text(verbatim: "\(currentIndex + 1) / \(queue.count) · " + player.remainingTime.mmss)
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }
                    .buttonStyle(.borderless)
                    .listRowSeparator(.hidden)
                } else if viewedRecord == nil && !queue.isEmpty {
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

                ForEach(viewedRecord == nil ? visible : [], id: \.position) { item in
                    let isCurrent = item.position == currentIndex
                    QueueRow(song: item.song, isCurrent: isCurrent,
                             showHandle: !editMode.isEditing && !filtering,
                             onTap: { player.jump(to: item.position) }) {
                        queueMenu(item.song, position: item.position, current: currentIndex)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .id(item.position)
                    // Deslizar a la derecha: quitar de la cola (Cola es el primer apartado,
                    // así que hacia ese lado no hay otro apartado al que ir)
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            player.removeFromQueue(at: IndexSet(integer: item.position))
                        } label: {
                            Label("Quitar", systemImage: "minus.circle")
                        }
                    }
                }
                .onMove { source, destination in
                    player.moveInQueue(from: source, to: destination)
                }
                .onDelete(perform: deleteAction(visible))
                .moveDisabled(filtering)
            }
            .listStyle(.plain)
            .environment(\.editMode, $editMode)
            .pinnedSearch($searchText, prompt: "Buscar en esta cola", place: .queue)
            .onAppear {
                proxy.scrollTo(currentIndex, anchor: .center)
            }
        }
        .navigationDestination(item: $openAlbumID) { id in
            AlbumDetailView(albumID: id)
        }
        .navigationDestination(item: $openArtistID) { id in
            ArtistDetailView(artistID: id, albumArtists: false)
        }
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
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

    /// Opciones del «⋯» de cada canción de la cola (como en Musicolet)
    @ViewBuilder
    private func queueMenu(_ song: Song, position: Int, current: Int) -> some View {
        Section {
            Button { router.songInfo = song } label: {
                Label("Información de canción", systemImage: "info.circle")
            }
            Button(role: .destructive) {
                player.removeFromQueue(at: IndexSet(integer: position))
            } label: {
                Label("Quitar de esta cola", systemImage: "minus.circle")
            }
        }
        Section {
            if position != current {
                Button { player.playNext(song) } label: {
                    Label("Reproducir después de la actual", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
            }
            Button { songForPlaylist = song } label: {
                Label("Añadir o quitar de playlist", systemImage: "text.badge.plus")
            }
            Button { library.toggleFavorite(song) } label: {
                if library.isFavorite(song) {
                    Label("Quitar de favoritas", systemImage: "heart.slash")
                } else {
                    Label("Añadir a favoritas", systemImage: "heart")
                }
            }
        }
        Section {
            if position >= current {
                Button { player.setSleepAfterSongs(position - current + 1) } label: {
                    Label("Parar después de esta canción", systemImage: "stop.circle")
                }
            }
            Button { openAlbumID = song.albumKey } label: {
                Label("Ir al álbum", systemImage: "square.stack")
            }
            Button {
                openArtistID = (library.splitArtists(song.artist).first ?? song.artist).lowercased()
            } label: {
                Label("Ir al artista", systemImage: "music.mic")
            }
            Button { router.editTags([song]) } label: {
                Label("Editar etiquetas", systemImage: "pencil")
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

/// Fila de la cola: ≡ para arrastrar, carátula, título / artista / álbum, duración y «⋯».
/// La que suena va recuadrada con el color de la app.
private struct QueueRow<MenuItems: View>: View {
    let song: Song
    let isCurrent: Bool
    let showHandle: Bool
    let onTap: () -> Void
    @ViewBuilder let menu: () -> MenuItems
    @Environment(PlayerManager.self) private var player

    var body: some View {
        HStack(spacing: 10) {
            if showHandle {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(width: 22)
            }
            Button(action: onTap) {
                HStack(spacing: 12) {
                    ArtworkView(song: song, size: 56, cornerRadius: 8)
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.4))
                                PlayingIndicator(isPlaying: player.isPlaying).foregroundStyle(.white)
                            }
                        }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.title)
                            .font(.body.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        Text(song.artist)
                            .font(.subheadline)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        HStack {
                            Text(song.album)
                            Spacer(minLength: 6)
                            Text(song.duration.mmss).monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(Color.brand.opacity(0.8)) : AnyShapeStyle(.tertiary))
                    }
                    .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu(content: menu) { MoreGlyph() }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.brand.opacity(0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.brand.opacity(0.7), lineWidth: 1.5)
                    }
            }
        }
        .contextMenu(menuItems: menu)
    }
}
