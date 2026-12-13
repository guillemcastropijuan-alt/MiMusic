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
    private func apply(_ sort: SongSort, ascending: Bool, to songs: [Song]) {
        let sorted = sort.sorted(songs, ascending: ascending,
                                 playCounts: stats.playCounts(), lastPlayed: stats.lastPlayedDates())
        withAnimation { library.setSongs(sorted, for: playlistID) }
    }
    @State private var showPhotoPicker = false
    @State private var searchText = ""

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let playlist = library.playlists.first(where: { $0.id == playlistID }) {
            let songs = library.songs(in: playlist)
            List {
                // Cabecera con la foto de la playlist (tócala para verla en grande;
                // para cambiarla, en el menú ⋯)
                VStack(spacing: 10) {
                    PlaylistCoverView(playlist: playlist, size: 200)
                        .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
                        .onTapGesture { showBigCover = true }
                        .padding(.top, 8)
                    Text(playlist.name).font(.title2.bold()).multilineTextAlignment(.center)
                    Text("\(songs.count) canciones · \(Int(songs.reduce(0) { $0 + $1.duration } / 60)) min")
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
    @State private var searchText = ""

    var body: some View {
        NavigationStack {
            List(library.search(searchText)) { song in
                Button {
                    if selected.contains(song.id) { selected.remove(song.id) } else { selected.insert(song.id) }
                } label: {
                    HStack {
                        SongRow(song: song)
                        Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selected.contains(song.id) ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Buscar")
            .navigationTitle(loc(title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(selected.isEmpty ? loc(actionTitle) : "\(loc(actionTitle)) (\(selected.count))") {
                        let ordered = library.songs.filter { selected.contains($0.id) }.map(\.id)
                        if let playlistID { library.add(ordered, to: playlistID) }
                        onPick?(ordered)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}
