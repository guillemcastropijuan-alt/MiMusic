import Foundation
import SwiftUI

/// Idioma de la app. Los textos de la app están escritos en español y se traducen
/// con los archivos Localizable.strings de en.lproj (inglés) y ca.lproj (catalán).
/// Lo que no tiene traducción se queda en español.

/// Texto traducido
func loc(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

/// Texto traducido con datos dentro: loc("Se parará tras %lld canciones", 3)
func loc(_ key: String, _ args: CVarArg...) -> String {
    String(format: loc(key), locale: appLocale, arguments: args)
}

/// "1 canción" / "12 canciones"
func songsText(_ n: Int) -> String { n == 1 ? loc("1 canción") : loc("%lld canciones", n) }
/// "1 vez" / "12 veces"
func timesText(_ n: Int) -> String { n == 1 ? loc("1 vez") : loc("%lld veces", n) }
/// "1 escucha" / "12 escuchas"
func playsText(_ n: Int) -> String { n == 1 ? loc("1 escucha") : loc("%lld escuchas", n) }

/// Idioma con el que se ha abierto la app (para fechas y números)
var appLocale: Locale {
    Locale(identifier: Bundle.main.preferredLocalizations.first ?? "es")
}

extension Text {
    /// Texto que viene de una variable: lo traduce si hay traducción (y no falla con "%")
    init(ui key: String) {
        self.init(verbatim: loc(key))
    }
}

/// Idiomas que se pueden elegir en Ajustes
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, es, ca, en, pt, de
    case zh = "zh-Hans"
    case ko

    var id: String { rawValue }

    /// El nombre de cada idioma, escrito en ese idioma
    var name: String {
        switch self {
        case .system: return loc("Automático (idioma del iPhone)")
        case .es: return "Español"
        case .ca: return "Català"
        case .en: return "English"
        case .pt: return "Português"
        case .de: return "Deutsch"
        case .zh: return "简体中文"
        case .ko: return "한국어"
        }
    }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .system
    }

    /// Se aplica la próxima vez que se abra la app (iOS lo lee al arrancar)
    func apply() {
        let d = UserDefaults.standard
        d.set(rawValue, forKey: "appLanguage")
        if self == .system {
            d.removeObject(forKey: "AppleLanguages")
        } else {
            d.set([rawValue], forKey: "AppleLanguages")
        }
    }
}
