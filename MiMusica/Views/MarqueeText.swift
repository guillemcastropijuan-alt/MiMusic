import SwiftUI

/// Texto de una línea que, si no cabe, se desplaza de vez en cuando para leerlo entero
/// (espera unos segundos, se mueve hasta el final, espera y vuelve al principio).
struct MarqueeText: View {
    let text: String
    var font: Font = .body
    var alignment: Alignment = .leading

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var overflow: CGFloat { max(0, textWidth - boxWidth) }

    var body: some View {
        // Texto oculto que marca la altura de la línea
        Text(text)
            .font(font)
            .lineLimit(1)
            .opacity(0)
            .frame(maxWidth: .infinity, alignment: alignment)
            .overlay(alignment: overflow > 0 ? .leading : alignment) {
                Text(text)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(GeometryReader { g in
                        Color.clear.onAppear { textWidth = g.size.width }
                            .onChange(of: g.size.width) { _, w in textWidth = w }
                    })
                    .offset(x: offset)
            }
            .background(GeometryReader { g in
                Color.clear.onAppear { boxWidth = g.size.width }
                    .onChange(of: g.size.width) { _, w in boxWidth = w }
            })
            .clipped()
            .mask(edgeFade)
            .task(id: "\(text)|\(Int(overflow))") { await scrollLoop() }
    }

    /// Bordes difuminados solo cuando el texto se mueve
    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [overflow > 0 ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 10)
            Color.black
            LinearGradient(colors: [.black, overflow > 0 ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: 10)
        }
    }

    private func scrollLoop() async {
        offset = 0
        guard overflow > 0 else { return }
        let distance = overflow + 12
        let duration = Double(distance) / 30 // 30 puntos por segundo
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            withAnimation(.linear(duration: duration)) { offset = -distance }
            try? await Task.sleep(for: .seconds(duration + 2))
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.4)) { offset = 0 }
        }
    }
}
