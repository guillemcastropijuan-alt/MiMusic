import SwiftUI
import UIKit

/// Conecta con la lista de verdad (UIScrollView) para saber por dónde vas y moverla
@Observable
final class ScrollController {
    /// 0 arriba del todo, 1 abajo del todo
    var fraction: CGFloat = 0
    /// Si hay suficiente contenido como para que tenga sentido la barra
    var isScrollable = false
    @ObservationIgnored weak var scrollView: UIScrollView?

    func scroll(to f: CGFloat) {
        guard let sv = scrollView else { return }
        let top = -sv.adjustedContentInset.top
        let maxY = sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom
        guard maxY > top else { return }
        sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: top + (maxY - top) * min(1, max(0, f))), animated: false)
    }

    fileprivate func update(_ sv: UIScrollView) {
        let top = -sv.adjustedContentInset.top
        let maxY = sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom
        let scrollable = maxY - top > sv.bounds.height * 0.8
        if scrollable != isScrollable { isScrollable = scrollable }
        guard maxY > top else { return }
        let f = min(1, max(0, (sv.contentOffset.y - top) / (maxY - top)))
        if abs(f - fraction) > 0.002 { fraction = f }
    }
}

/// Se pone dentro del contenido de la lista para encontrar su UIScrollView
struct ScrollControllerLink: UIViewRepresentable {
    let controller: ScrollController

    func makeUIView(context: Context) -> LinkView {
        let v = LinkView()
        v.controller = controller
        return v
    }

    func updateUIView(_ uiView: LinkView, context: Context) { uiView.controller = controller }

    final class LinkView: UIView {
        weak var controller: ScrollController?
        private var observations: [NSKeyValueObservation] = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observations = []
            guard window != nil else { return }
            var v = superview
            while let current = v, !(current is UIScrollView) { v = current.superview }
            guard let sv = v as? UIScrollView else { return }
            controller?.scrollView = sv
            let handler: (UIScrollView) -> Void = { [weak self] sv in
                DispatchQueue.main.async { self?.controller?.update(sv) }
            }
            observations = [
                sv.observe(\.contentOffset, options: [.initial, .new]) { sv, _ in handler(sv) },
                sv.observe(\.contentSize, options: [.new]) { sv, _ in handler(sv) }
            ]
        }
    }
}

/// Barra lateral para bajar rápido: muestra dónde estás y, al arrastrarla, la letra
/// del álbum por el que vas
struct FastScroller: View {
    let controller: ScrollController
    /// Texto que se enseña según la posición (0…1)
    let label: (CGFloat) -> String
    let onLeft: Bool
    @State private var dragging = false
    @State private var lastLabel = ""

    var body: some View {
        HStack(spacing: 0) {
            if !onLeft { Spacer(minLength: 0) }
            strip
            if onLeft { Spacer(minLength: 0) }
        }
        .padding(.vertical, 8)
        .opacity(controller.isScrollable ? 1 : 0)
    }

    private var strip: some View {
        GeometryReader { g in
            let trackHeight = g.size.height
            let thumbHeight: CGFloat = 44
            let y = (trackHeight - thumbHeight) * controller.fraction
            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color.secondary.opacity(dragging ? 0.3 : 0.15))
                    .frame(width: dragging ? 6 : 4)
                    .frame(maxHeight: .infinity)
                Capsule()
                    .fill(.tint)
                    .frame(width: dragging ? 10 : 6, height: thumbHeight)
                    .shadow(color: .black.opacity(0.25), radius: 3)
                    .offset(y: y)
            }
            .frame(width: g.size.width, height: trackHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if dragging {
                    // Burbuja con la letra mientras arrastras
                    Text(verbatim: lastLabel)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .frame(minWidth: 62, minHeight: 62)
                        .padding(.horizontal, 8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(radius: 8)
                        .fixedSize()
                        .offset(x: onLeft ? 70 : -70, y: max(0, min(trackHeight - 62, y + thumbHeight / 2 - 31)))
                        .transition(.scale.combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !dragging { withAnimation(.snappy) { dragging = true } }
                        let f = (v.location.y - thumbHeight / 2) / max(1, trackHeight - thumbHeight)
                        let clamped = min(1, max(0, f))
                        controller.scroll(to: clamped)
                        let text = label(clamped)
                        if text != lastLabel {
                            lastLabel = text
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                    .onEnded { _ in withAnimation(.snappy) { dragging = false } }
            )
        }
        .frame(width: 28)
        .blocksTabSwipe()
        .allowsHitTesting(controller.isScrollable)
    }
}
