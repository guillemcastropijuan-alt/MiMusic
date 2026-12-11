import SwiftUI
import UniformTypeIdentifiers

/// Pestaña Biblioteca: Canciones, Álbumes, Artistas, Géneros y Años
struct LibraryHomeView: View {
    @Environment(LibraryStore.self) private var library
    @State private var showImporter = false

    var body: some View {
        List {
            if library.isScanning && library.scanTotal > 0 {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Leyendo canciones… \(library.scanDone) de \(library.scanTotal)")
                            .font(.subheadline)
                        ProgressView(value: Double(library.scanDone), total: Double(max(library.scanTotal, 1)))
                    }
                }
            }

            Section {
                NavigationLink { SongsView() } label: {
                    LibraryRow(title: "Canciones", icon: "music.note", count: library.songs.count)
                }
                NavigationLink { AlbumsView() } label: {
                    LibraryRow(title: "Álbumes", icon: "square.stack", count: nil)
                }
                NavigationLink { GroupListView(kind: .artist) } label: {
                    LibraryRow(title: "Artistas", icon: "music.mic", count: nil)
                }
                NavigationLink { GroupListView(kind: .genre) } label: {
                    LibraryRow(title: "Géneros", icon: "guitars", count: nil)
                }
                NavigationLink { GroupListView(kind: .year) } label: {
                    LibraryRow(title: "Años", icon: "calendar", count: nil)
                }
            }
        }
        .navigationTitle("Biblioteca")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: { Image(systemName: "plus") }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }
}

private struct LibraryRow: View {
    let title: String
    let icon: String
    let count: Int?

    var body: some View {
        HStack {
            Label(title, systemImage: icon)
                .font(.title3)
            Spacer()
            if let count {
                Text("\(count)").foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Lista de artistas, géneros o años
struct GroupListView: View {
    let kind: GroupKind
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""

    var body: some View {
        let groups = library.groups(for: kind).filter {
            searchText.isEmpty || $0.title.localizedStandardContains(searchText)
        }

        List(groups) { group in
            NavigationLink {
                GroupSongsView(title: group.title, songs: group.songs)
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(song: group.coverSong, size: 52, cornerRadius: kind == .artist ? 26 : 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title).font(.headline).lineLimit(1)
                        Text("\(group.songs.count) \(group.songs.count == 1 ? "canción" : "canciones")")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(kind.title)
        .searchable(text: $searchText, prompt: "Buscar")
        .overlay {
            if library.songs.isEmpty {
                ContentUnavailableView("Aún no hay música", systemImage: "music.note")
            } else if groups.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

/// Canciones de un artista, género o año
struct GroupSongsView: View {
    let title: String
    let songs: [Song]
    @Environment(PlayerManager.self) private var player
    @State private var songForPlaylist: Song?

    var body: some View {
        List {
            PlayShuffleButtons(songs: songs)
                .listRowSeparator(.hidden)
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button { player.play(songs, startAt: index) } label: {
                    SongRow(song: song)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    SongMenuItems(song: song, onAddToPlaylist: { songForPlaylist = song })
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
    }
}
