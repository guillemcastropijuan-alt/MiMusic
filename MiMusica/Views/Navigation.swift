import SwiftUI

/// En qué pestaña está cada pantalla
private struct AppTabKey: EnvironmentKey {
    static let defaultValue: AppTab = .albums
}

extension EnvironmentValues {
    var appTab: AppTab {
        get { self[AppTabKey.self] }
        set { self[AppTabKey.self] = newValue }
    }
}

/// Las pantallas que se abren dentro de una pestaña (un álbum, un artista…) se apuntan aquí
/// para que deslizar hacia la izquierda (o hacia abajo en Álbumes) las cierre.
private struct SwipeBackModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTab) private var tab
    @Environment(Router.self) private var router
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                router.registerPop(tab, id: id) { dismiss() }
            }
            .onDisappear {
                router.unregisterPop(tab, id: id)
            }
    }
}

extension View {
    /// Para pantallas abiertas dentro de una pestaña (no para la principal)
    func swipeBackEnabled() -> some View {
        modifier(SwipeBackModifier())
    }

    /// Este control se arrastra (barra de tiempo, deslizadores): deslizar sobre él no cambia de apartado
    func blocksTabSwipe() -> some View {
        modifier(BlocksTabSwipe())
    }

    /// Avisa de si la lista está arriba del todo (ponlo en la primera fila)
    func reportsScrollTop() -> some View {
        overlay(alignment: .top) { TopSentinel() }
    }
}

/// Una fila invisible dentro de la lista: busca el scroll de UIKit que la contiene
/// y se lo pasa al Router, que mira su posición real al empezar a deslizar.
private struct TopSentinel: View {
    @Environment(\.appTab) private var tab
    @Environment(Router.self) private var router

    var body: some View {
        ScrollProbe { scrollView in
            router.setScrollView(scrollView, for: tab)
        }
        .frame(height: 1)
        .allowsHitTesting(false)
    }
}

private struct ScrollProbe: UIViewRepresentable {
    let found: (UIScrollView) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.isUserInteractionEnabled = false
        v.found = found
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.found = found
    }

    final class ProbeView: UIView {
        var found: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let v = view {
                if let scroll = v as? UIScrollView {
                    found?(scroll)
                    return
                }
                view = v.superview
            }
        }
    }
}

/// Apunta en el Router la zona que ocupa un control que se arrastra
private struct BlocksTabSwipe: ViewModifier {
    @Environment(\.appTab) private var tab
    @Environment(Router.self) private var router
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { g in
                    Color.clear
                        .onAppear { router.setNoSwipeZone(id, tab: tab, rect: g.frame(in: .global)) }
                        .onChange(of: g.frame(in: .global)) { _, rect in
                            router.setNoSwipeZone(id, tab: tab, rect: rect)
                        }
                }
            }
            .onDisappear { router.setNoSwipeZone(id, tab: tab, rect: nil) }
    }
}


// MARK: - Color de la franja de arriba

extension View {
    /// La zona de la hora, la batería y la cámara se pinta de este color en esta pantalla
    /// `key` identifica el color (la canción, el álbum): solo se actualiza cuando cambia
    func topAreaColor(_ color: Color, key: String) -> some View {
        modifier(TopAreaColor(color: color, key: key))
    }
}

private struct TopAreaColor: ViewModifier {
    let color: Color
    let key: String
    @Environment(\.appTab) private var tab
    @Environment(Router.self) private var router
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { router.setTopFill(id, tab: tab, key: key, color: color) }
            .onChange(of: key) { _, k in router.setTopFill(id, tab: tab, key: k, color: color) }
            .onDisappear { router.setTopFill(id, tab: tab, key: key, color: nil) }
    }
}

extension Color {
    /// Este color con esa opacidad encima del fondo del sistema, ya mezclado (opaco)
    func blended(_ opacity: Double, over base: UIColor = .systemBackground) -> Color {
        let top = UIColor(self)
        return Color(UIColor { traits in
            let b = base.resolvedColor(with: traits)
            let t = top.resolvedColor(with: traits)
            var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            b.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            t.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            let o = CGFloat(opacity)
            return UIColor(red: r1 + (r2 - r1) * o, green: g1 + (g2 - g1) * o,
                           blue: b1 + (b2 - b1) * o, alpha: 1)
        })
    }
}

// MARK: - Barra de búsqueda fija

private struct MiniPlayerGapKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Alto del mini reproductor que flota abajo (para que la barra de abajo no quede debajo)
    var miniPlayerGap: CGFloat {
        get { self[MiniPlayerGapKey.self] }
        set { self[MiniPlayerGapKey.self] = newValue }
    }
}

extension View {
    /// Buscador siempre visible (no se esconde al bajar), arriba o abajo según Personalización
    func pinnedSearch(_ text: Binding<String>, prompt: String, place: SearchPlace) -> some View {
        modifier(PinnedSearch(text: text, prompt: prompt, place: place))
    }
}

private struct PinnedSearch: ViewModifier {
    @Binding var text: String
    let prompt: String
    let place: SearchPlace
    @Environment(AppSettings.self) private var settings
    @Environment(Router.self) private var router
    @Environment(\.appTab) private var tab
    @FocusState private var focused: Bool
    @State private var barHeight: CGFloat = 0
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let shown = settings.prefs.searchShown(place)
        let bottom = shown && settings.prefs.searchAtBottom(place)
        content
            .safeAreaInset(edge: bottom ? .bottom : .top, spacing: 0) {
                if shown {
                    bar(bottom: bottom)
                        // Abajo del todo; el mini reproductor se coloca justo encima
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                            barHeight = h
                            router.setBottomBar(id, tab: tab, height: bottom ? h : 0)
                        }
                }
            }
            .onAppear { router.setBottomBar(id, tab: tab, height: bottom ? barHeight : 0) }
            .onDisappear { router.setBottomBar(id, tab: tab, height: nil) }
            .onChange(of: bottom) { _, b in router.setBottomBar(id, tab: tab, height: b ? barHeight : 0) }
            .onChange(of: shown) { _, s in if !s { text = "" } }
    }

    /// Fina mientras no escribes; al tocarla se pone a tamaño normal
    private func bar(bottom: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(focused ? .body : .footnote)
                .foregroundStyle(.secondary)
            TextField(loc(prompt), text: $text)
                .font(focused ? .body : .subheadline)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if focused {
                Button("Cancelar") { text = ""; focused = false }
                    .font(.subheadline)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, focused ? 9 : 5)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: focused ? 12 : 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .padding(.horizontal, 12)
        .padding(.vertical, focused ? 8 : 4)
        .background(.bar)
        .overlay(alignment: bottom ? .top : .bottom) { Divider() }
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}
