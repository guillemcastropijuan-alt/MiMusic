import SwiftUI
import UIKit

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
        library.playStats = { [weak stats] in (stats?.playCounts() ?? [:], stats?.lastPlayedDates() ?? [:]) }
        Self.styleBackButtons()
        let startPrefs = AppSettings().prefs
        AppBackground.setSkin(startPrefs.skin)
        AppBackground.apply(startPrefs.backgroundTint.flatMap(AccentChoice.init(rawValue:)))
        _library = State(initialValue: library)
        _stats = State(initialValue: stats)
        _player = State(initialValue: player)
    }

    /// El texto de "atrás" (Álbumes, Biblioteca, Géneros…) siempre en blanco; la flecha, del color elegido
    private static func styleBackButtons() {
        func back() -> UIBarButtonItemAppearance {
            let item = UIBarButtonItemAppearance(style: .plain)
            item.normal.titleTextAttributes = [.foregroundColor: UIColor.white]
            item.highlighted.titleTextAttributes = [.foregroundColor: UIColor.white.withAlphaComponent(0.6)]
            return item
        }
        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        standard.backButtonAppearance = back()
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.backButtonAppearance = back()
        let bar = UINavigationBar.appearance()
        bar.standardAppearance = standard
        bar.compactAppearance = standard
        bar.scrollEdgeAppearance = edge
        bar.compactScrollEdgeAppearance = edge
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(stats)
                .environment(player)
                .environment(router)
                .tint(settings.accent.color)
                // Diseño de toda la interfaz
                .environment(\.skin, settings.prefs.skin)
                .fontDesign(settings.prefs.skin.fontDesign)
                // Modo oscuro / claro / el del iPhone
                .preferredColorScheme(settings.prefs.colorMode == "dark" ? .dark
                                      : settings.prefs.colorMode == "light" ? .light : nil)
                .task { await library.rescan() }
                .task { await PlusStore.shared.start() }
                .onChange(of: PlusStore.shared.isPlus, initial: true) { _, on in
                    settings.plusChanged(on)
                    player.applyPlus()
                }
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
    @Environment(PlayerManager.self) private var player
    @State private var visited: Set<AppTab> = []
    @AppStorage("showLyrics") private var showLyrics = false
    /// Desplazamiento mientras arrastras a los lados (la pestaña sigue al dedo)
    @State private var dragX: CGFloat = 0
    /// Mientras termina la animación de cambio de apartado no empieza otro deslizamiento
    @State private var switching = false
    /// Dirección del gesto, decidida al empezar a mover el dedo
    @State private var dragAxis: Axis?
    @State private var downStartedAtTop = false
    @State private var lastDragStart: CGPoint = .zero
    /// Al soltar sin cambiar de apartado: el de al lado sigue en su sitio (fuera de la
    /// pantalla) mientras el actual vuelve; si no, cruzaba la pantalla como si cambiaras
    @State private var returning: (tab: AppTab, side: CGFloat)?
    /// Alto del mini reproductor (para dejar ese hueco al final de las listas)
    @State private var miniHeight: CGFloat = 0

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

            GeometryReader { geo in
                let width = geo.size.width
                let index = tabs.firstIndex(of: router.tab) ?? 0
                let neighbor: AppTab? = dragX < 0 ? tabs[safe: index + 1] : (dragX > 0 ? tabs[safe: index - 1] : returning?.tab)
                let side: CGFloat = dragX != 0 ? (dragX < 0 ? 1 : -1) : (returning?.side ?? 1)

                ZStack {
                    ForEach(tabs) { tab in
                        let isCurrent = tab == router.tab
                        let isNeighbor = tab == neighbor
                        if visited.contains(tab) || isCurrent || isNeighbor {
                            content(for: tab)
                                .environment(\.appTab, tab)
                                // Al cambiar el color se rehace cada apartado menos Ajustes
                                // (así no te saca de la pantalla donde lo estás cambiando)
                                .id("\(router.resetTokens[tab, default: 0])-\(tab == .settings ? "" : settings.accent.rawValue + (settings.prefs.backgroundTint ?? "") + settings.prefs.skin.rawValue)")
                                // Hueco para el mini reproductor al final de las listas (no en Sonando).
                                // Así el tamaño de cada apartado no cambia al entrar en Sonando
                                // y no hay ese "estirón" de medio segundo.
                                // (como margen de las listas: llega también a las de Listas y Ajustes,
                                // donde el hueco por zona segura no se respetaba)
                                .environment(\.miniPlayerGap, bottomGap(for: tab, prefs: prefs))
                                .contentMargins(.bottom, bottomGap(for: tab, prefs: prefs), for: .scrollContent)
                                .contentMargins(.bottom, bottomGap(for: tab, prefs: prefs), for: .scrollIndicators)
                                // Cada apartado recortado a su sitio: así su fondo (p. ej. la carátula
                                // difuminada de Sonando) no invade el de al lado durante la transición
                                .frame(width: width, height: geo.size.height)
                                // Recortado a los lados, pero sin cortar por arriba/abajo: así el color
                                // de cada pantalla llega hasta la zona de la cámara (sin franja negra)
                                .mask { SideClip(top: !prefs.tabBarAtTop, bottom: prefs.tabBarAtTop) }
                                .offset(x: isCurrent ? dragX : (isNeighbor ? dragX + side * width : 0))
                                .opacity(isCurrent || isNeighbor ? 1 : 0)
                                .allowsHitTesting(isCurrent && dragX == 0)
                                .accessibilityHidden(!isCurrent)
                        }
                    }
                }
                .frame(width: width, height: geo.size.height)
                .mask { SideClip(top: !prefs.tabBarAtTop, bottom: prefs.tabBarAtTop) }
                // El mini reproductor flota encima, abajo; se desvanece al ir a Sonando
                // (siguiendo al dedo si llegas deslizando)
                .overlay(alignment: .bottom) {
                    if prefs.showMiniPlayer {
                        let opacity = miniOpacity(neighbor: neighbor, width: width)
                        MiniPlayerView()
                            .padding(.top, 4)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { miniHeight = $0 }
                            .padding(.bottom, router.bottomBarHeight(router.tab))
                            .opacity(opacity)
                            .allowsHitTesting(opacity > 0.5)
                            .animation(.easeOut(duration: 0.2), value: router.tab)
                    }
                }
                // A los lados: gesto de UIKit que cancela el toque de debajo (no abre nada sin querer)
                .background(
                    TabSwipeRecognizer(
                        canBegin: { start, direction in
                            // Sin apartado hacia ese lado (p. ej. a la derecha desde Cola) no hace nada,
                            // y así el gesto queda libre para la fila (deslizar para quitar de la cola)
                            let i = tabs.firstIndex(of: router.tab) ?? 0
                            let hasNeighbor = direction < 0 ? i + 1 < tabs.count : i > 0
                            return !switching && hasNeighbor && settings.prefs.swipeChangesTab && !router.isDraggingControl
                                && !router.isInNoSwipeZone(start)
                        },
                        onChanged: { dx in swipeChanged(dx, tabs: tabs) },
                        onEnded: { dx, px in swipeEnded(dx, px, tabs: tabs, width: width) }
                    )
                )
                // Hacia abajo: volver atrás dentro del mismo apartado
                .simultaneousGesture(
                    DragGesture(minimumDistance: 15, coordinateSpace: .global)
                        .onChanged { value in dragChanged(value, tabs: tabs) }
                        .onEnded { value in dragEnded(value, tabs: tabs, width: width) }
                )
            }
            .frame(maxHeight: .infinity)

            if !prefs.tabBarAtTop { TabBarView(tabs: tabs, atTop: false) }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        // La franja de arriba (cámara, hora) del color de la pantalla que estás viendo
        .background {
            // Mientras deslizas, la franja de arriba también se desliza: la mitad de una
            // pantalla y la mitad de la otra (antes saltaba de color de golpe al soltar,
            // que era el tirón al pasar de Buscar a Biblioteca)
            let width = UIScreen.main.bounds.width
            let index = tabs.firstIndex(of: router.tab) ?? 0
            let neighbor: AppTab? = dragX < 0 ? tabs[safe: index + 1] : (dragX > 0 ? tabs[safe: index - 1] : returning?.tab)
                let side: CGFloat = dragX != 0 ? (dragX < 0 ? 1 : -1) : (returning?.side ?? 1)
            ZStack {
                topBackground(for: router.tab)
                    .offset(x: dragX)
                if let neighbor {
                    topBackground(for: neighbor)
                        .offset(x: dragX + side * width)
                }
            }
            .ignoresSafeArea()
            .clipped()
        }
        .onAppear {
            router.visibleTabs = tabs
            if !tabs.contains(router.tab) { router.select(tabs.first ?? .settings) }
            prepareNeighbors(of: router.tab, in: tabs)
        }
        .onChange(of: router.tab) { _, tab in prepareNeighbors(of: tab, in: tabs) }
        .onChange(of: tabs) { _, newTabs in
            router.visibleTabs = newTabs
            // Si ocultas la pestaña en la que estás, pasa a otra
            if !newTabs.contains(router.tab) { router.select(newTabs.first ?? .settings) }
        }
        .modifier(RouterSheets(inPlayer: false))
        // Sonando por encima (diseños sin esa pestaña), como una tarjeta que se baja deslizando
        .sheet(isPresented: $router.playerSheet) {
            NowPlayingView()
                .environment(\.isPlayerSheet, true)
                .environment(\.appTab, .nowPlaying)
                .modifier(RouterSheets(inPlayer: true))
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(skinCorner)
        }
        .sheet(isPresented: $router.settingsSheet) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Hecho") { router.settingsSheet = false }.fontWeight(.semibold)
                        }
                    }
            }
        }
    }

    private var skinCorner: CGFloat { settings.prefs.skin == .appleMusic ? 38 : 16 }

    /// Lo que se ve detrás de la hora y la cámara en cada apartado
    @ViewBuilder
    private func topBackground(for tab: AppTab) -> some View {
        // En Sonando, el mismo fondo de la carátula desde arriba del todo (sin franja
        // que cambie de color al entrar); en el resto, el color de la pantalla
        if tab == .nowPlaying, let song = player.current {
            NowPlayingBackdrop(song: song, skin: settings.prefs.skin)
                .ignoresSafeArea()
                .clipped()
        } else {
            (router.topFill(tab) ?? Color(uiColor: .systemBackground))
                .ignoresSafeArea()
        }
    }

    /// Espacio que dejan las listas al final para que el mini reproductor no tape nada
    private func bottomGap(for tab: AppTab, prefs: DesignPrefs) -> CGFloat {
        prefs.showMiniPlayer && tab != .nowPlaying ? miniHeight : 0
    }

    /// Visibilidad del mini reproductor: 0 en Sonando, 1 en el resto, y entre medias mientras deslizas
    private func miniOpacity(neighbor: AppTab?, width: CGFloat) -> Double {
        let progress = width > 0 ? Double(min(1, abs(dragX) / width)) : 0
        if router.tab == .nowPlaying { return progress }
        if neighbor == .nowPlaying { return 1 - progress }
        return 1
    }

    /// Deja ya creados los apartados de al lado: al deslizar no hay que construirlos
    /// en mitad del gesto (eso era lo que daba tirones)
    private func prepareNeighbors(of tab: AppTab, in tabs: [AppTab]) {
        visited.insert(tab)
        guard let i = tabs.firstIndex(of: tab) else { return }
        if let left = tabs[safe: i - 1] { visited.insert(left) }
        if let right = tabs[safe: i + 1] { visited.insert(right) }
    }

    /// Mientras mueves el dedo a los lados, el apartado sigue al dedo y asoma el de al lado
    private func dragChanged(_ value: DragGesture.Value, tabs: [AppTab]) {
        // Si estás moviendo la barra de tiempo u otro control, no cuenta
        if router.isDraggingControl {
            if dragX != 0 { withAnimation(.spring(duration: 0.3)) { dragX = 0 } }
            dragAxis = .vertical
            return
        }
        // Un gesto nuevo (si el anterior se canceló sin terminar, no se queda enganchado)
        if value.startLocation != lastDragStart {
            lastDragStart = value.startLocation
            dragAxis = nil
        }
        let dx = value.translation.width, dy = value.translation.height
        if dragAxis == nil {
            guard abs(dx) > 18 || abs(dy) > 18 else { return }
            // Desde el borde izquierdo actúa el "atrás" del propio iPhone
            if value.startLocation.x < 30 { dragAxis = .vertical; return }
            dragAxis = abs(dx) > abs(dy) * 1.8 ? .horizontal : .vertical
            // Para volver atrás bajando: la lista tiene que estar ya arriba del todo al empezar
            // (salvo desde el borde derecho, donde están las asas ≡ para reordenar listas)
            let fromReorderHandles = value.startLocation.x > UIScreen.main.bounds.width - 60
            downStartedAtTop = dragAxis == .vertical && dy > 0 && !fromReorderHandles
                && router.isAtTop(router.tab, at: value.startLocation)
        }
    }

    /// Mientras arrastras a los lados (gesto de UIKit), el apartado sigue al dedo
    private func swipeChanged(_ dx: CGFloat, tabs: [AppTab]) {
        guard !switching else { return }
        dragAxis = .horizontal
        // El apartado sigue al dedo poco a poco; un amago corto (zona muerta) no mueve nada
        let dead: CGFloat = 40
        var x = abs(dx) <= dead ? 0 : dx - (dx > 0 ? dead : -dead)
        // Si cambias de dirección hacia un lado donde no hay apartado, apenas se mueve (como un tope)
        let i = tabs.firstIndex(of: router.tab) ?? 0
        let hasNeighbor = x < 0 ? i + 1 < tabs.count : i > 0
        if x != 0 && !hasNeighbor { x /= 5 }
        dragX = x
    }

    /// Al soltar: cambia de apartado si has arrastrado lo suficiente; si no, vuelve a su sitio
    private func swipeEnded(_ dx: CGFloat, _ px: CGFloat, tabs: [AppTab], width: CGFloat) {
        guard !switching else { return }
        dragAxis = nil
        downStartedAtTop = false
        let index = tabs.firstIndex(of: router.tab) ?? 0
        let target = dx < 0 ? tabs[safe: index + 1] : tabs[safe: index - 1]
        // Cambia si has arrastrado un 30 %, o con un gesto rápido hacia ese lado
        // (la inercia tiene que ir en la misma dirección que el dedo)
        let flick = abs(px) > width * 0.6 && abs(dx) > 40 && (px < 0) == (dx < 0)
        if let target, abs(dx) > width * 0.3 || flick {
            switching = true
            withAnimation(.spring(duration: 0.28)) {
                dragX = dx < 0 ? -width : width
            } completion: {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) {
                    router.select(target)
                    dragX = 0
                }
                switching = false
            }
        } else if dragX != 0 {
            let index = tabs.firstIndex(of: router.tab) ?? 0
            if let n = dragX < 0 ? tabs[safe: index + 1] : tabs[safe: index - 1] {
                returning = (n, dragX < 0 ? 1 : -1)
            }
            withAnimation(.easeOut(duration: 0.18)) { dragX = 0 } completion: {
                if dragX == 0 { returning = nil }
            }
        }
    }

    /// Al soltar: cambia de apartado si has arrastrado lo suficiente; si no, vuelve a su sitio.
    /// Deslizar hacia abajo (claro y estando arriba del todo) vuelve atrás en el mismo apartado.
    private func dragEnded(_ value: DragGesture.Value, tabs: [AppTab], width: CGFloat) {
        let axis = dragAxis
        dragAxis = nil
        let dx = value.translation.width, dy = value.translation.height
        let px = value.predictedEndTranslation.width, py = value.predictedEndTranslation.height

        // Lo horizontal lo lleva el gesto de UIKit
        if axis == .horizontal { return }
        _ = px

        guard !router.isDraggingControl, settings.prefs.swipeDownGoesBack else { return }
        let startedAtTop = downStartedAtTop
        downStartedAtTop = false
        _ = py
        let down = dy > 150 && dy > abs(dx) * 2.5
        if down, startedAtTop, router.isAtTop(router.tab, at: value.startLocation) {
            withAnimation { _ = router.popTop(router.tab) }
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
        case .home: NavigationStack { HomeView() }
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
    /// Qué icono tiene que dar el saltito: solo el de la pestaña a la que vas
    /// (vale igual tocando la barra que deslizando)
    @State private var bounce: [AppTab: Int] = [:]

    @Namespace private var indicator
    private var skin: Skin { settings.prefs.skin }

    var body: some View {
        Group {
            switch settings.prefs.skin.tabBar {
            case .bar: classicBar
            case .spotify: spotifyBar
            case .floating: floatingBar
            case .textUnderline: textBar
            case .dots: dotsBar
            }
        }
        .onChange(of: router.tab) { _, new in bounce[new, default: 0] += 1 }
        .sensoryFeedback(.selection, trigger: router.tab)
        .sensoryFeedback(.impact(weight: .light), trigger: router.resetTokens)
    }

    private func select(_ tab: AppTab) {
        withAnimation(.easeInOut(duration: 0.2)) { router.select(tab) }
    }

    private var appBackground: some View {
        Color(uiColor: .systemBackground)
            .id((settings.prefs.backgroundTint ?? "-") + settings.prefs.skin.rawValue)
            .ignoresSafeArea(edges: atTop ? .top : .bottom)
    }

    // MARK: Original

    private var classicBar: some View {
        let showLabels = settings.prefs.showTabLabels
        return HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = router.tab == tab
                Button { select(tab) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon(for: skin))
                            .font(.system(size: showLabels ? 23 : 25, weight: .medium))
                            .symbolEffect(.bounce, value: bounce[tab, default: 0])
                            .frame(height: 28)
                        if showLabels {
                            Text(tab.title(for: skin))
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .foregroundStyle(selected ? settings.accent.color : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .padding(.bottom, atTop ? 6 : (showLabels ? 0 : 4))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title(for: skin))
            }
        }
        .padding(.bottom, atTop ? 0 : 2)
        // Siempre del color de fondo elegido (negro si no hay ninguno), sin que se
        // transparente la carátula de lo que haya detrás
        .background { appBackground }
        .overlay(alignment: atTop ? .bottom : .top) { Divider() }
    }

    // MARK: Tipo Spotify: iconos rellenos en blanco, sin línea, fundido hacia el fondo

    private var spotifyBar: some View {
        let showLabels = settings.prefs.showTabLabels
        return HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = router.tab == tab
                Button { select(tab) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon(for: skin))
                            .symbolVariant(selected ? .fill : .none)
                            .font(.system(size: 22, weight: selected ? .bold : .regular))
                            .scaleEffect(selected ? 1.08 : 1)
                            .frame(height: 26)
                        if showLabels {
                            Text(tab.title(for: skin))
                                .font(.system(size: 10, weight: selected ? .bold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, atTop ? 8 : 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title(for: skin))
            }
        }
        .background {
            LinearGradient(colors: [Color(uiColor: .systemBackground).opacity(0.85), Color(uiColor: .systemBackground)],
                           startPoint: atTop ? .bottom : .top, endPoint: atTop ? .top : .bottom)
                .id((settings.prefs.backgroundTint ?? "-") + settings.prefs.skin.rawValue)
                .ignoresSafeArea(edges: atTop ? .top : .bottom)
        }
    }

    // MARK: Tipo Apple Music: cápsula flotante con la pestaña elegida resaltada

    private var floatingBar: some View {
        let showLabels = settings.prefs.showTabLabels
        // Buscar va aparte, en su propio círculo a la derecha
        let main = tabs.filter { $0 != .search }
        return HStack(spacing: 10) {
            capsuleTabs(main, showLabels: showLabels)
            if tabs.contains(.search) {
                let selected = router.tab == .search
                Button { select(.search) } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(selected ? settings.accent.color : Color.primary.opacity(0.8))
                        .frame(width: showLabels ? 58 : 50, height: showLabels ? 58 : 50)
                        .background(.regularMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.15), radius: 14, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AppTab.search.title)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, atTop ? 4 : 6)
        .padding(.bottom, atTop ? 6 : 0)
        .background { appBackground }
    }

    private func capsuleTabs(_ tabs: [AppTab], showLabels: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let selected = router.tab == tab
                Button { select(tab) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.icon(for: skin))
                            .font(.system(size: 19, weight: .semibold))
                            .symbolEffect(.bounce, value: bounce[tab, default: 0])
                            .frame(height: 24)
                        if showLabels {
                            Text(tab.title(for: skin))
                                .font(.system(size: 9, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .foregroundStyle(selected ? settings.accent.color : Color.primary.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if selected {
                            Capsule().fill(Color.primary.opacity(0.1))
                                .matchedGeometryEffect(id: "sel", in: indicator)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title(for: skin))
            }
        }
        .padding(5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 4)
    }

    // MARK: Tipo Musicolet: solo texto, con una raya debajo de la elegida

    private var textBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(tabs) { tab in
                        let selected = router.tab == tab
                        Button { select(tab) } label: {
                            VStack(spacing: 6) {
                                Text(tab.title(for: skin).uppercased())
                                    .font(.system(size: 13, weight: selected ? .bold : .semibold))
                                    .foregroundStyle(selected ? settings.accent.color : Color.secondary)
                                ZStack {
                                    Capsule().fill(Color.clear).frame(height: 3)
                                    if selected {
                                        Capsule().fill(settings.accent.color).frame(height: 3)
                                            .matchedGeometryEffect(id: "line", in: indicator)
                                    }
                                }
                            }
                            .fixedSize()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(tab)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, atTop ? 6 : 10)
                .padding(.bottom, atTop ? 0 : 4)
            }
            .onChange(of: router.tab) { _, t in withAnimation { proxy.scrollTo(t, anchor: .center) } }
        }
        .background { appBackground }
        .overlay(alignment: atTop ? .bottom : .top) { Divider() }
    }

    // MARK: Vinilo: iconos redondeados y un punto debajo de la elegida

    private var dotsBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = router.tab == tab
                Button { select(tab) } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.icon(for: skin))
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                            .symbolEffect(.bounce, value: bounce[tab, default: 0])
                            .frame(width: 44, height: 34)
                            .background {
                                if selected {
                                    Circle().fill(settings.accent.color.opacity(0.18))
                                        .matchedGeometryEffect(id: "bubble", in: indicator)
                                }
                            }
                        Circle().fill(selected ? settings.accent.color : .clear).frame(width: 5, height: 5)
                    }
                    .foregroundStyle(selected ? settings.accent.color : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .padding(.bottom, atTop ? 4 : 0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title(for: skin))
            }
        }
        .background { appBackground }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}


/// Máscara que recorta solo a los lados; por arriba (o abajo) deja que el fondo
/// llegue a la zona de la cámara y de la barra de inicio
private struct SideClip: View {
    let top: Bool
    let bottom: Bool

    var body: some View {
        Rectangle()
            .padding(.top, top ? -200 : 0)
            .padding(.bottom, bottom ? -200 : 0)
    }
}


/// Hojas que se abren desde cualquier sitio (editar etiquetas, información, carátula,
/// cola). Van dos veces: en la pantalla principal y dentro de Sonando cuando está por
/// encima, porque una hoja solo se puede abrir desde lo que está delante.
struct RouterSheets: ViewModifier {
    let inPlayer: Bool
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content
            .sheet(item: gated(\.tagEditor)) { selection in
                TagEditorSheet(songs: selection.songs)
            }
            .sheet(item: gated(\.songInfo)) { song in
                SongInfoSheet(song: song)
            }
            .sheet(item: gated(\.artworkEditor)) { selection in
                ArtworkEditorSheet(songs: selection.songs)
            }
            .sheet(isPresented: Binding(
                get: { router.queueSheet && router.playerSheet == inPlayer },
                set: { if !$0 { router.queueSheet = false } })) {
                NavigationStack {
                    QueueView()
                        .environment(\.appTab, .nowPlaying)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Hecho") { router.queueSheet = false }.fontWeight(.semibold)
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
    }

    private func gated<T>(_ key: ReferenceWritableKeyPath<Router, T?>) -> Binding<T?> {
        Binding(
            get: { router.playerSheet == inPlayer ? router[keyPath: key] : nil },
            set: { router[keyPath: key] = $0 }
        )
    }
}

private struct IsPlayerSheetKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Sonando abierto por encima (y no como pestaña)
    var isPlayerSheet: Bool {
        get { self[IsPlayerSheetKey.self] }
        set { self[IsPlayerSheetKey.self] = newValue }
    }
}
