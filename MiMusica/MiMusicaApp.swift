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
        let library = LibraryStore()
        let player = PlayerManager(stats: stats)
        // Recupera las colas y la canción donde lo dejaste (también si la abre el widget)
        player.restore(songs: library.songs)
        _library = State(initialValue: library)
        _stats = State(initialValue: stats)
        _player = State(initialValue: player)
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
                .onChange(of: library.isScanning) { _, scanning in
                    if !scanning { player.updateLibrary(library.songs) }
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        // Detecta canciones nuevas pasadas desde el ordenador o Archivos
                        Task { await library.rescan() }
                    case .background, .inactive:
                        player.saveState()
                    @unknown default:
                        break
                    }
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
        @Bindable var router = router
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
        .sheet(item: $router.tagEditor) { selection in
            TagEditorSheet(songs: selection.songs)
        }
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
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = router.tab == tab
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.25)) { router.tab = tab }
                } label: {
                    VStack(spacing: 7) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? Color.pink : Color.secondary)
                            .scaleEffect(selected ? 1.1 : 1)
                            .frame(height: 24)
                        ZStack {
                            Capsule().fill(Color.clear).frame(height: 3)
                            if selected {
                                Capsule()
                                    .fill(Color.pink)
                                    .frame(width: 22, height: 3)
                                    .matchedGeometryEffect(id: "indicador", in: indicator)
                            }
                        }
                    }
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
        .sensoryFeedback(.selection, trigger: router.tab)
    }
}
