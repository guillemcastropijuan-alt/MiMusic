import PhotosUI
import SwiftUI

struct PlaylistDetailView: View {
    let playlistID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var showPicker = false
    @State private var showRename = false
    @State private var newName = ""
    @State private var editMode: EditMode = .inactive
    @State private var photoItem: PhotosPickerItem?
    @State private var showBigCover = false
    @Environment(StatsStore.self) private var stats

    /// Reordena la playlist de verdad (se guarda así)
    /// Ordena y se queda recordado: lo que añadas después se coloca en su sitio
    private func apply(_ sort: SongSort, ascending: Bool, to songs: [Song]) {
        withAnimation { library.sortPlaylist(playlistID, by: sort, ascending: ascending) }
    }
    @State private var showPhotoPicker = false
    @State private var searchText = ""

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @Environment(\.skin) private var skin

    @ViewBuilder
    private var bodyContent: some View {
        if let playlist = library.playlists.first(where: { $0.id == playlistID }) {
            let songs = library.songs(in: playlist)
            List {
                // Cabecera con la foto de la playlist (tócala para verla en grande;
                // para cambiarla, en el menú ⋯)
                VStack(alignment: skin == .spotify ? .leading : .center, spacing: 10) {
                    PlaylistCoverView(playlist: playlist, size: skin == .spotify ? 240 : skin == .musicolet ? 150 : 200)
                        .clipShape(RoundedRectangle(cornerRadius: skin == .vinyl ? 200 : skin == .spotify ? 4 : 0, style: .continuous))
                        .overlay {
                            if skin == .vinyl {
                                Circle().fill(Color(uiColor: .systemBackground)).frame(width: 18, height: 18)
                            }
                        }
                        .shadow(color: .black.opacity(skin == .spotify ? 0.5 : 0.25), radius: 16, y: 8)
                        .onTapGesture { showBigCover = true }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    Text(playlist.name)
                        .font(skin == .spotify ? .title.weight(.heavy)
                              : skin == .vinyl ? .system(.title, design: .rounded).weight(.heavy) : .title2.bold())
                        .multilineTextAlignment(skin == .spotify ? .leading : .center)
                    Text(verbatim: songsText(songs.count) + " · " + loc("%lld min", Int(songs.reduce(0) { $0 + $1.duration } / 60)))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if songs.isEmpty {
                        Button { showPicker = true } label: {
                            Label("Añadir canciones", systemImage: "plus")
                        }
                        .buttonStyle(PillButtonStyle(filled: true))
                        .padding(.top, 6)
                    } else {
                        PlayShuffleButtons(songs: songs, name: playlist.name)
                            .padding(.top, 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
                .listRowSeparator(.hidden)
                .reportsScrollTop()

                let shown = searchText.isEmpty ? songs : songs.filter {
                    $0.title.localizedStandardContains(searchText) || $0.artist.localizedStandardContains(searchText)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(shown, startAt: index, from: playlist.name) } label: {
                        SongRow(song: song)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete(perform: editMode.isEditing && searchText.isEmpty ? { (offsets: IndexSet) -> Void in
                    var updated = songs
                    updated.remove(atOffsets: offsets)
                    library.setSongs(updated, for: playlistID)
                } : nil)
                .onMove(perform: searchText.isEmpty ? { from, to in
                    var updated = songs
                    updated.move(fromOffsets: from, toOffset: to)
                    library.setSongs(updated, for: playlistID)
                } : nil)
            }
            .listStyle(.plain)
            .pinnedSearch($searchText, prompt: "Buscar en esta lista", place: .songLists)
            .environment(\.editMode, $editMode)
            .navigationTitle(playlist.name)
            .navigationBarTitleDisplayMode(.inline)
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        library.setPlaylistCover(data, for: playlistID)
                    }
                    photoItem = nil
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !songs.isEmpty {
                        if editMode.isEditing {
                            Button("Hecho") { withAnimation { editMode = .inactive } }
                        } else {
                            Menu("Ordenar") {
                                Button {
                                    library.sortPlaylist(playlistID, by: nil, ascending: true)
                                    withAnimation { editMode = .active }
                                } label: {
                                    Label("Manualmente", systemImage: "line.3.horizontal")
                                }
                                Divider()
                                ForEach(SongSort.allCases) { sort in
                                    Menu {
                                        Button(sort.ascendingName) { apply(sort, ascending: true, to: songs) }
                                        Button(sort.descendingName) { apply(sort, ascending: false, to: songs) }
                                    } label: {
                                        Label(sort.name, systemImage: sort.icon)
                                    }
                                }
                            }
                        }
                    }
                    Menu {
                        Button { showPicker = true } label: { Label("Añadir canciones", systemImage: "plus") }
                        Button { newName = playlist.name; showRename = true } label: {
                            Label("Cambiar nombre", systemImage: "pencil")
                        }
                        Button { showPhotoPicker = true } label: {
                            Label("Cambiar foto", systemImage: "photo")
                        }
                        if library.playlistCover(for: playlistID) != nil {
                            Button(role: .destructive) { library.removePlaylistCover(for: playlistID) } label: {
                                Label("Quitar foto", systemImage: "photo.badge.minus")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showPicker) { SongPickerSheet(playlistID: playlistID) }
            .fullScreenCover(isPresented: $showBigCover) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    PlaylistCoverView(playlist: playlist, size: UIScreen.main.bounds.width - 32)
                }
                .overlay(alignment: .topTrailing) {
                    Button { showBigCover = false } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .white.opacity(0.25))
                    }
                    .padding()
                }
                .onTapGesture { showBigCover = false }
            }
            .alert("Cambiar nombre", isPresented: $showRename) {
                TextField("Nombre", text: $newName)
                Button("Guardar") { library.renamePlaylist(playlistID, to: newName) }
                Button("Cancelar", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("Playlist borrada", systemImage: "music.note.list")
        }
    }
}

/// Selector múltiple de canciones para una playlist
struct SongPickerSheet: View {
    var playlistID: UUID? = nil
    var title = "Añadir canciones"
    var actionTitle = "Añadir"
    /// Si no es para una playlist: qué hacer con las elegidas
    var onPick: (([String]) -> Void)? = nil
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    /// Lo que había al abrir (para una playlist: sus canciones, ya marcadas)
    @State private var initial: Set<String> = []
    @State private var loaded = false
    @State private var searchText = ""
    @State private var confirmDiscard = false

    private var added: Set<String> { selected.subtracting(initial) }
    private var removed: Set<String> { initial.subtracting(selected) }
    private var hasChanges: Bool { !added.isEmpty || !removed.isEmpty }

    /// Texto del botón grande de abajo
    private var saveTitle: String {
        if playlistID == nil { return selected.isEmpty ? loc(actionTitle) : "\(loc(actionTitle)) (\(selected.count))" }
        switch (added.count, removed.count) {
        case (0, 0): return loc("Sin cambios")
        case (let a, 0): return a == 1 ? loc("Añadir 1 canción") : loc("Añadir %lld canciones", a)
        case (0, let r): return r == 1 ? loc("Quitar 1 canción") : loc("Quitar %lld canciones", r)
        case (let a, let r): return loc("Guardar (+%lld / −%lld)", a, r)
        }
    }

    var body: some View {
        NavigationStack {
            List(library.search(searchText)) { song in
                let isOn = selected.contains(song.id)
                Button {
                    if isOn { selected.remove(song.id) } else { selected.insert(song.id) }
                } label: {
                    HStack {
                        SongRow(song: song)
                        if initial.contains(song.id) && isOn {
                            Text("En la lista").font(.caption2).foregroundStyle(.secondary)
                        }
                        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            // El buscador siempre visible arriba; no hace falta salir de él para añadir
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar")
            .navigationTitle(loc(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if hasChanges { confirmDiscard = true } else { dismiss() }
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text("Cerrar"))
                }
            }
            // Botón grande abajo: siempre a mano, también mientras buscas
            .safeAreaInset(edge: .bottom) {
                Button { save() } label: {
                    Text(verbatim: saveTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .disabled(playlistID == nil ? selected.isEmpty : !hasChanges)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .confirmationDialog("Tienes cambios sin guardar", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(saveTitle) { save() }
                Button("Descartar los cambios", role: .destructive) { dismiss() }
                Button("Seguir eligiendo", role: .cancel) {}
            }
        }
        // Que no se cierre sin querer arrastrando hacia abajo si hay cambios
        .interactiveDismissDisabled(hasChanges)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let playlistID, let playlist = library.playlists.first(where: { $0.id == playlistID }) {
                initial = Set(playlist.songIDs)
                selected = initial
            }
        }
    }

    private func save() {
        if let playlistID {
            if !removed.isEmpty { library.remove(Array(removed), from: playlistID) }
            let ordered = library.songs.filter { added.contains($0.id) }.map(\.id)
            if !ordered.isEmpty { library.add(ordered, to: playlistID) }
        } else {
            let ordered = library.songs.filter { selected.contains($0.id) }.map(\.id)
            onPick?(ordered)
        }
        dismiss()
    }
}

/// Crear playlist con un campo de nombre grande y legible
struct NewPlaylistSheet: View {
    var title = "Nueva playlist"
    var placeholder = "Nombre de la playlist"
    var icon = "music.note.list"
    var buttonTitle = "Crear"
    var initialName = ""
    let onCreate: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: icon)
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(.tint)
                    .padding(.top, 24)
                TextField(loc(placeholder), text: $name)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 12)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { create() }
                Button { create() } label: {
                    Text(verbatim: loc(buttonTitle)).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding(.horizontal, 24)
            .navigationTitle(loc(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
            .onAppear {
                if name.isEmpty { name = initialName }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private func create() {
        onCreate(name)
        dismiss()
    }
}
