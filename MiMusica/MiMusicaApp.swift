import SwiftUI

@main
struct MiMusicaApp: App {
    @State private var library: LibraryStore
    @State private var stats: StatsStore
    @State private var player: PlayerManager
    @State private var router = Router()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let stats = StatsStore()
        _library = State(initialValue: LibraryStore())
        _stats = State(initialValue: stats)
        _player = State(initialValue: PlayerManager(stats: stats))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .environment(stats)
                .environment(player)
                .environment(router)
                .tint(.pink)
                .task { await library.rescan() }
                .onChange(of: scenePhase) { _, phase in
                    // Al volver a la app, detecta canciones nuevas pasadas desde el ordenador o Archivos
                    if phase == .active { Task { await library.rescan() } }
                }
        }
    }
}

/// Pantalla principal: barra de pestañas arriba (como Musicolet) y el contenido debajo.
/// Cada pestaña conserva su estado (lo que habías abierto) al cambiar de una a otra.
struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(LibraryStore.self) private var library
    @State private var visited: Set<AppTab> = [.albums]

    var body: some View {
        VStack(spacing: 0) {
            TopTabBar()

            if library.isScanning && library.scanTotal > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Leyendo canciones… \(library.scanDone) de \(library.scanTotal)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView(value: Double(library.scanDone), total: Double(max(library.scanTotal, 1)))
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }

            ZStack {
                ForEach(AppTab.allCases) { tab in
                    if visited.contains(tab) {
                        content(for: tab)
                            .opacity(router.tab == tab ? 1 : 0)
                            .allowsHitTesting(router.tab == tab)
                            .accessibilityHidden(router.tab != tab)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if router.tab != .nowPlaying { MiniPlayerView() }
            }
        }
        .onChange(of: router.tab) { _, tab in visited.insert(tab) }
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .queue: NavigationStack { QueueView() }
        case .nowPlaying: NowPlayingView()
        case .albums: NavigationStack { AlbumsView() }
        case .artists: NavigationStack { ArtistsView() }
        case .genres: NavigationStack { GroupListView(kind: .genre) }
        case .lists: NavigationStack { ListsView() }
        case .search: NavigationStack { SearchView() }
        case .settings: NavigationStack { SettingsView() }
        }
    }
}

struct TopTabBar: View {
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = router.tab == tab
                Button {
                    router.tab = tab
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: .semibold))
                            .frame(height: 24)
                        Capsule()
                            .fill(selected ? Color.pink : Color.clear)
                            .frame(height: 3)
                            .padding(.horizontal, 6)
                    }
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .padding(.top, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}
