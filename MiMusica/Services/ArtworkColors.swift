import CoreImage
import SwiftUI
import UIKit

/// Color principal de cada carátula (para teñir el reproductor y las cabeceras)
@MainActor
final class ArtworkColors {
    static let shared = ArtworkColors()
    private var cache: [String: UIColor] = [:]
    private let context = CIContext(options: [.workingColorSpace: NSNull()])

    func uiColor(for song: Song?) -> UIColor? {
        guard let song else { return nil }
        if let cached = cache[song.id] { return cached }
        guard let image = ArtworkCache.shared.image(for: song),
              let input = CIImage(image: image),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [
                  kCIInputImageKey: input,
                  kCIInputExtentKey: CIVector(cgRect: input.extent)
              ]),
              let output = filter.outputImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output, toBitmap: &pixel, rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: nil)
        let average = UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                              blue: CGFloat(pixel[2]) / 255, alpha: 1)

        // Más saturado y con un brillo medio para que quede bien de fondo
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        average.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let color = UIColor(hue: h, saturation: min(1, s * 1.35 + 0.05),
                            brightness: min(max(b, 0.32), 0.7), alpha: 1)
        cache[song.id] = color
        return color
    }

    func color(for song: Song?) -> Color {
        uiColor(for: song).map { Color(uiColor: $0) } ?? Color.pink.opacity(0.6)
    }
}
