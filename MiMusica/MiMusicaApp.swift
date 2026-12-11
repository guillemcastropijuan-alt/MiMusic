import SwiftUI

@main
struct MiMusicaApp: App {
    @State private var library: LibraryStore
    @State private var stats: StatsStore
    @State private var player: PlayerManager
    @State private var router = Router()
    @State private var settings = AppSettings()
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
                .id(settings.accent)
                .environment(settings)
                .environment(library)
                .environment(stats)
                .environment(player)
                .environment(router)
                .tint(settings.accent.color)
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
    @Environment(AppSettings.self) private var settings
    @State private var visited: Set<AppTab> = []
    @AppStorage("showLyrics") private var showLyrics = false

    var body: some View {
        @Bindable var router = router
        let prefs = settings.prefs
        let tabs = prefs.visibleTabs

        VStack(spacing: 0) {
            if prefs.tabBarAtTop { TabBarView(tabs: tabs, atTop: true) }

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
                ForEach(tabs) { tab in
                    if visited.contains(tab) || router.tab == tab {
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
                DragGesture(minimumDistance: 45, coordinateSpace: .global)
                    .onEnded { value in handleSwipe(value, tabs: tabs) },
                including: router.tab == .settings ? .subviews : .all
            )

            // El mini reproductor va en su propio hueco: nunca tapa el contenido
            if prefs.showMiniPlayer && router.tab != .nowPlaying {
                MiniPlayerView()
                    .padding(.top, prefs.tabBarAtTop ? 0 : 4)
            }

            if !prefs.tabBarAtTop { TabBarView(tabs: tabs, atTop: false) }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            if !tabs.contains(router.tab) { router.select(tabs.first ?? .settings) }
            visited.insert(router.tab)
        }
        .onChange(of: router.tab) { _, tab in visited.insert(tab) }
        .onChange(of: tabs) { _, newTabs in
            // Si ocultas la pestaña en la que estás, pasa a otra
            if !newTabs.contains(router.tab) { router.select(newTabs.first ?? .settings) }
        }
        .sheet(item: $router.tagEditor) { selection in
            TagEditorSheet(songs: selection.songs)
        }
    }

    /// Deslizar: derecha = atrás dentro del apartado (y, al llegar al principio, apartado anterior);
    /// izquierda = apartado siguiente; abajo = volver (Sonando, Cola, Álbumes).
    /// Hace falta un gesto claro: largo, rápido y bastante recto.
    private func handleSwipe(_ value: DragGesture.Value, tabs: [AppTab]) {
        guard !router.isDraggingControl else { return }
        // Desde el borde izquierdo ya actúa el "atrás" del propio iPhone
        guard value.startLocation.x > 30 else { return }
        let prefs = settings.prefs
        let dx = value.translation.width, dy = value.translation.height
        let px = value.predictedEndTranslation.width, py = value.predictedEndTranslation.height

        let horizontal = abs(dx) > 120 && abs(px) > 200 && abs(dx) > abs(dy) * 2.5
        let down = dy > 160 && py > 260 && dy > abs(dx) * 2.5

        if horizontal {
            withAnimation(.easeInOut(duration: 0.2)) {
                if dx > 0 {
                    if prefs.swipeLeftGoesBack, router.popTop(router.tab) { return }
                    if prefs.swipeChangesTab { router.moveTab(by: -1, in: tabs) }
                } else if prefs.swipeChangesTab {
                    router.moveTab(by: 1, in: tabs)
                }
            }
        } else if prefs.swipeDownGoesBack, down {
            switch router.tab {
            case .nowPlaying:
                if !showLyrics { withAnimation { router.goBackTab(visible: tabs) } }
            case .queue:
                if router.atTop[.queue] ?? true { withAnimation { router.goBackTab(visible: tabs) } }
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
        case .artists: NavigationStack { ArtistsView() }
        case .genres: NavigationStack { GroupListView(kind: .genre) }
        case .lists: NavigationStack { ListsView() }
        case .search: NavigationStack { SearchView() }
        case .settings: NavigationStack { SettingsView() }
        }
    }
}

/// Barra de pestañas (abajo o arriba, según Personalización).
/// Tocar la pestaña en la que ya estás vuelve a su pantalla principal.
struct TabBarView: View {
    let tabs: [AppTab]
    let atTop: Bool
    @Environment(Router.self) private var router
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let showLabels = settings.prefs.showTabLabels
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = router.tab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { router.select(tab) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: showLabels ? 23 : 25, weight: .medium))
                            .symbolEffect(.bounce, value: selected)
                            .frame(height: 28)
                        if showLabels {
                            Text(tab.title)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .foregroundStyle(selected ? Color.brand : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .padding(.bottom, atTop ? 6 : (showLabels ? 0 : 4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .padding(.bottom, atTop ? 0 : 2)
        .background(.bar, ignoresSafeAreaEdges: atTop ? .top : .bottom)
        .overlay(alignment: atTop ? .bottom : .top) { Divider() }
        .sensoryFeedback(.selection, trigger: router.tab)
        .sensoryFeedback(.impact(weight: .light), trigger: router.resetTokens)
    }
}
