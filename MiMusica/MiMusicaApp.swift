import SwiftUI

@main
struct MiMusicaApp: App {
    @State private var library = LibraryStore()
    @State private var player = PlayerManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(library)
                .environment(player)
                .tint(.pink)
                .task { await library.rescan() }
                .onChange(of: scenePhase) { _, phase in
                    // Al volver a la app, detecta canciones nuevas pasadas desde el ordenador o Archivos
                    if phase == .active { Task { await library.rescan() } }
                }
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            NavigationStack { SongsView() }
                .withMiniPlayer()
                .tabItem { Label("Canciones", systemImage: "music.note") }

            NavigationStack { AlbumsView() }
                .withMiniPlayer()
                .tabItem { Label("Álbumes", systemImage: "square.stack") }

            NavigationStack { PlaylistsView() }
                .withMiniPlayer()
                .tabItem { Label("Playlists", systemImage: "music.note.list") }
        }
    }
}
