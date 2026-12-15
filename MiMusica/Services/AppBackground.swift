import UIKit
import SwiftUI

/// Fondo de color para toda la app. Se cambian los colores de fondo del sistema
/// (los que usan todas las listas y pantallas) por una mezcla con el color elegido,
/// así no hay que tocar cada pantalla una a una.
enum AppBackground {
    /// Color elegido (nil = fondo normal)
    nonisolated(unsafe) static var tint: UIColor?

    static func apply(_ choice: AccentChoice?) {
        tint = choice.map { UIColor($0.color) }
        installIfNeeded()
    }

    nonisolated(unsafe) private static var installed = false

    private static func installIfNeeded() {
        guard !installed else { return }
        installed = true
        swap(#selector(getter: UIColor.systemBackground), #selector(getter: UIColor.mm_systemBackground))
        swap(#selector(getter: UIColor.systemGroupedBackground), #selector(getter: UIColor.mm_systemGroupedBackground))
        swap(#selector(getter: UIColor.secondarySystemGroupedBackground), #selector(getter: UIColor.mm_secondarySystemGroupedBackground))
        swap(#selector(getter: UIColor.secondarySystemBackground), #selector(getter: UIColor.mm_secondarySystemBackground))
    }

    private static func swap(_ a: Selector, _ b: Selector) {
        guard let m1 = class_getClassMethod(UIColor.self, a),
              let m2 = class_getClassMethod(UIColor.self, b) else { return }
        method_exchangeImplementations(m1, m2)
    }

    /// Mezcla el color base con el elegido (más fuerte en oscuro, suave en claro)
    static func tinted(_ base: UIColor, amount dark: CGFloat, _ light: CGFloat) -> UIColor {
        UIColor { traits in
            let b = base.resolvedColor(with: traits)
            guard let t = tint?.resolvedColor(with: traits) else { return b }
            let k = traits.userInterfaceStyle == .dark ? dark : light
            var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            b.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            t.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return UIColor(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k,
                           blue: b1 + (b2 - b1) * k, alpha: a1)
        }
    }
}

extension UIColor {
    // Tras el intercambio, llamar a mm_… da el color original del sistema
    @objc class var mm_systemBackground: UIColor {
        AppBackground.tinted(UIColor.mm_systemBackground, amount: 0.16, 0.08)
    }
    @objc class var mm_systemGroupedBackground: UIColor {
        AppBackground.tinted(UIColor.mm_systemGroupedBackground, amount: 0.16, 0.10)
    }
    @objc class var mm_secondarySystemGroupedBackground: UIColor {
        AppBackground.tinted(UIColor.mm_secondarySystemGroupedBackground, amount: 0.22, 0.05)
    }
    @objc class var mm_secondarySystemBackground: UIColor {
        AppBackground.tinted(UIColor.mm_secondarySystemBackground, amount: 0.22, 0.10)
    }
}
