import SwiftUI
import UIKit

/// Deslizar a los lados para cambiar de apartado, hecho con un gesto de UIKit.
/// Con el gesto de SwiftUI, al deslizar también se "tocaba" lo que había debajo
/// (por ejemplo, se abría un álbum). Este gesto, al reconocerse, cancela los toques
/// y gestos que estaban en marcha debajo del dedo, así que no se abre nada.
struct TabSwipeRecognizer: UIViewRepresentable {
    /// Si se puede empezar desde ese punto (coordenadas de la ventana)
    /// Punto de inicio y hacia dónde va (negativo = izquierda)
    var canBegin: (CGPoint, CGFloat) -> Bool
    /// Desplazamiento horizontal mientras arrastras
    var onChanged: (CGFloat) -> Void
    /// Al soltar: desplazamiento y desplazamiento previsto (con la inercia)
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ uiView: InstallerView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class InstallerView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { coordinator?.attach(to: window) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: TabSwipeRecognizer
        private let pan = UIPanGestureRecognizer()
        private weak var window: UIWindow?
        private var start: CGPoint = .zero

        init(parent: TabSwipeRecognizer) {
            self.parent = parent
            super.init()
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            pan.delegate = self
            pan.addTarget(self, action: #selector(handle(_:)))
        }

        func attach(to window: UIWindow) {
            guard pan.view !== window else { return }
            pan.view?.removeGestureRecognizer(pan)
            window.addGestureRecognizer(pan)
            self.window = window
        }

        func detach() {
            pan.view?.removeGestureRecognizer(pan)
        }

        // MARK: Cuándo empieza

        func gestureRecognizerShouldBegin(_ gr: UIGestureRecognizer) -> Bool {
            guard let window, gr === pan else { return false }
            // Con una hoja abierta (etiquetas, información…) no se cambia de apartado
            if window.rootViewController?.presentedViewController != nil { return false }
            let t = pan.translation(in: window)
            let v = pan.velocity(in: window)
            let loc = pan.location(in: window)
            let startPoint = CGPoint(x: loc.x - t.x, y: loc.y - t.y)
            // Solo si el movimiento es claramente horizontal
            let horizontal = abs(t.x) > abs(t.y) * 1.8 || (abs(t.x) < 1 && abs(v.x) > abs(v.y) * 1.8)
            guard horizontal else { return false }
            // Desde el borde izquierdo actúa el "atrás" del propio iPhone
            guard startPoint.x >= 30 else { return false }
            // Si debajo hay algo que se desplaza a los lados (un carrusel), manda eso
            if Self.isOverHorizontalScroller(window.hitTest(startPoint, with: nil)) { return false }
            guard parent.canBegin(startPoint, abs(t.x) >= 1 ? t.x : v.x) else { return false }
            start = startPoint
            return true
        }

        func gestureRecognizer(_ gr: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        private static func isOverHorizontalScroller(_ view: UIView?) -> Bool {
            var v = view
            while let current = v {
                // Las barras deslizantes (fundido, volumen…) también se mueven a los lados
                if current is UISlider { return true }
                if let scroll = current as? UIScrollView,
                   scroll.isScrollEnabled,
                   scroll.contentSize.width > scroll.bounds.width + 1 {
                    return true
                }
                v = current.superview
            }
            return false
        }

        // MARK: Mientras dura

        @objc private func handle(_ gr: UIPanGestureRecognizer) {
            guard let window else { return }
            let t = gr.translation(in: window)
            switch gr.state {
            case .began:
                cancelTouchesUnderFinger(in: window)
                parent.onChanged(t.x)
            case .changed:
                parent.onChanged(t.x)
            case .ended:
                let v = gr.velocity(in: window)
                parent.onEnded(t.x, t.x + v.x * 0.25)
            case .cancelled, .failed:
                parent.onEnded(0, 0)
            default:
                break
            }
        }

        /// Cancela lo que estuviera reconociendo un toque debajo del dedo (botones, enlaces, listas…)
        private func cancelTouchesUnderFinger(in window: UIWindow) {
            var view = window.hitTest(start, with: nil)
            while let current = view {
                for g in current.gestureRecognizers ?? [] where g !== pan && g.isEnabled {
                    g.isEnabled = false
                    g.isEnabled = true
                }
                view = current.superview
            }
        }
    }
}
