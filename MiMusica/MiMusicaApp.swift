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
                .tint(Color.brand)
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

/// Pantalla principal: contenido, mini reproductor y barra de pestañas abajo.
/// Cada pestaña conserva su estado (lo que habías abierto) al cambiar de una a otra.
/// Deslizar: izquierda = atrás (o pestaña siguiente si ya estás al principio), derecha = pestaña anterior,
/// abajo = atrás en Cola, Sonando y Álbumes.
struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(LibraryStore.self) private var library
    @State private var visited: Set<AppTab> = [.albums]
    @AppStorage("showLyrics") private var showLyrics = false

    var body: some View {
        @Bindable var router = router
        VStack(spacing: 0) {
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
                            .environment(\.appTab, tab)
                            .id(router.resetTokens[tab, default: 0])
                            .opacity(router.tab == tab ? 1 : 0)
                            .allowsHitTesting(router.tab == tab)
                            .accessibilityHidden(router.tab != tab)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .simultaneousGesture(
                DragGesture(minimumDistance: 30, coordinateSpace: .global)
                    .onEnded { value in handleSwipe(value.translation) },
                including: router.tab == .settings ? .subviews : .all
            )

            // El mini reproductor va en su propio hueco: nunca tapa el contenido
            if router.tab != .nowPlaying {
                MiniPlayerView()
            }

            TabBarView()
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onChange(of: router.tab) { _, tab in visited.insert(tab) }
        .sheet(item: $router.tagEditor) { selection in
            TagEditorSheet(songs: selection.songs)
        }
    }

    private func handleSwipe(_ t: CGSize) {
        guard !router.isDraggingControl else { return }
        let dx = t.width, dy = t.height
        if abs(dx) > 70, abs(dx) > abs(dy) * 1.6 {
            withAnimation(.easeInOut(duration: 0.2)) {
                if dx < 0 {
                    if !router.popTop(router.tab) { router.moveTab(by: 1) }
                } else {
                    router.moveTab(by: -1)
                }
            }
        } else if dy > 110, dy > abs(dx) * 2 {
            switch router.tab {
            case .nowPlaying:
                if !showLyrics { withAnimation { router.goBackTab() } }
            case .queue:
                if router.atTop[.queue] ?? true { withAnimation { router.goBackTab() } }
            case .albums:
                if router.atTop[.albums] ?? false { router.popTop(.albums) }
            default:
                break
            }
        }
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .queue: NavigationStack { QueueView() }
        case .nowPlaying: NowPlayingView()
        case .albums: NavigationStack { AlbumsView() }
        case .lists: NavigationStack { ListsView() }
        case .search: NavigationStack { SearchView() }
        case .settings: NavigationStack { SettingsView() }
        }
    }
}

/// Barra de pestañas (abajo), al estilo de iOS. Tocar la pestaña en la que ya estás vuelve a su pantalla principal.
struct TabBarView: View {
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = router.tab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { router.select(tab) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 23, weight: .medium))
                            .symbolEffect(.bounce, value: selected)
                            .frame(height: 28)
                        Text(tab.title)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Color.brand : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 2)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) { Divider() }
        .sensoryFeedback(.selection, trigger: router.tab)
        .sensoryFeedback(.impact(weight: .light), trigger: router.resetTokens)
    }
}
