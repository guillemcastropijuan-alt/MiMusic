import UIKit
import SwiftUI

/// Fondo de color para toda la app. Se cambian los colores de fondo del sistema
/// (los que usan todas las listas y pantallas) por una mezcla con el color elegido,
/// así no hay que tocar cada pantalla una a una.
enum AppBackground {
    /// Color elegido (nil = fondo normal)
    nonisolated(unsafe) static var tint: UIColor?

    /// Colores de fondo propios del diseño (en oscuro), p. ej. el casi negro de Spotify
    nonisolated(unsafe) static var skinBase: (main: UIColor, secondary: UIColor)?

    static func setSkin(_ skin: Skin) {
        switch skin {
        case .spotify:
            skinBase = (UIColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1), UIColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 1))
        case .musicolet:
            skinBase = (UIColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1), UIColor(red: 0.19, green: 0.19, blue: 0.21, alpha: 1))
        default:
            skinBase = nil
        }
        installIfNeeded()
    }

    /// El color de fondo del diseño, si lo tiene y estás en oscuro
    static func base(_ system: UIColor, secondary: Bool) -> UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark, let b = skinBase { return secondary ? b.secondary : b.main }
            return system.resolvedColor(with: traits)
        }
    }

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
        AppBackground.tinted(AppBackground.base(UIColor.mm_systemBackground, secondary: false), amount: 0.16, 0.08)
    }
    @objc class var mm_systemGroupedBackground: UIColor {
        AppBackground.tinted(AppBackground.base(UIColor.mm_systemGroupedBackground, secondary: false), amount: 0.16, 0.10)
    }
    @objc class var mm_secondarySystemGroupedBackground: UIColor {
        AppBackground.tinted(AppBackground.base(UIColor.mm_secondarySystemGroupedBackground, secondary: true), amount: 0.22, 0.05)
    }
    @objc class var mm_secondarySystemBackground: UIColor {
        AppBackground.tinted(AppBackground.base(UIColor.mm_secondarySystemBackground, secondary: true), amount: 0.22, 0.10)
    }
}
