import SwiftUI

/// Lista de géneros o años
struct GroupListView: View {
    let kind: GroupKind
    @Environment(LibraryStore.self) private var library
    @State private var searchText = ""

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        let groups = library.groups(for: kind).filter {
            searchText.isEmpty || $0.title.localizedStandardContains(searchText)
        }

        List(groups) { group in
            let isFirst = group.id == groups.first?.id
            NavigationLink {
                GroupSongsView(title: group.title, songs: group.songs)
            } label: {
                HStack(spacing: 12) {
                    ArtworkView(song: group.coverSong, size: 44, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title).font(.headline).lineLimit(1)
                        Text(verbatim: group.songs.count == 1 ? loc("1 canción") : loc("%lld canciones", group.songs.count))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .overlay(alignment: .top) { if isFirst { Color.clear.frame(height: 1).reportsScrollTop() } }
        }
        .listStyle(.plain)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: kind == .genre ? "Buscar género" : "Buscar año")
        .overlay {
            if library.songs.isEmpty {
                ContentUnavailableView("Aún no hay música", systemImage: "music.note")
            } else if groups.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }
}

/// Canciones de un género o año
struct GroupSongsView: View {
    let title: String
    let songs: [Song]

    var body: some View {
        SongListView(title: title, songs: songs)
    }
}
