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
