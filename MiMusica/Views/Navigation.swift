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

    /// Avisa de si la lista está arriba del todo (ponlo en la primera fila)
    func reportsScrollTop() -> some View {
        overlay(alignment: .top) { TopSentinel() }
    }
}

private struct TopSentinel: View {
    @Environment(\.appTab) private var tab
    @Environment(Router.self) private var router
    @State private var baseline: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let y = geo.frame(in: .global).minY
            Color.clear
                .onChange(of: y, initial: true) { _, newY in report(newY) }
                .onAppear { report(y) }
                .onDisappear { router.atTop[tab] = nil }
        }
        .frame(height: 1)
        .allowsHitTesting(false)
    }

    private func report(_ y: CGFloat) {
        if baseline == nil || y > (baseline ?? y) { baseline = y }
        router.atTop[tab] = y >= (baseline ?? y) - 6
    }
}
