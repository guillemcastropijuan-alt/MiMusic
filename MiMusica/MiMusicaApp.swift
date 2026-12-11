import SwiftUI

@main
struct MiMusicaApp: App {
    @State private var library: LibraryStore
    @State private var stats: StatsStore
    @State private var player: PlayerManager
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let stats = StatsStore()
        _library = State(initialValue: LibraryStore())
        _stats = State(initialValue: stats)
        _player = State(initialValue: PlayerManager(stats: stats))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(library)
                .environment(stats)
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
            NavigationStack { LibraryHomeView() }
                .withMiniPlayer()
                .tabItem { Label("Biblioteca", systemImage: "music.note.house") }

            NavigationStack { StatsView() }
                .withMiniPlayer()
                .tabItem { Label("Más escuchadas", systemImage: "chart.bar.fill") }

            NavigationStack { PlaylistsView() }
                .withMiniPlayer()
                .tabItem { Label("Playlists", systemImage: "music.note.list") }

            NavigationStack { SettingsView() }
                .withMiniPlayer()
                .tabItem { Label("Ajustes", systemImage: "gearshape") }
        }
    }
}
