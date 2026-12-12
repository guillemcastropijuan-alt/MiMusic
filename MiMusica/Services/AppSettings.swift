import Observation
import SwiftUI

/// Color principal de la app
enum AccentChoice: String, CaseIterable, Identifiable, Codable {
    case rojo, rosa, morado, azul, verde, naranja

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .rojo: return Color(red: 0.98, green: 0.18, blue: 0.33)
        case .rosa: return Color(red: 1.0, green: 0.38, blue: 0.68)
        case .morado: return Color(red: 0.62, green: 0.36, blue: 0.96)
        case .azul: return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .verde: return Color(red: 0.2, green: 0.78, blue: 0.4)
        case .naranja: return Color(red: 1.0, green: 0.55, blue: 0.1)
        }
    }

    var name: String {
        switch self {
        case .rojo: return loc("Rojo")
        case .rosa: return loc("Rosa")
        case .morado: return loc("Morado")
        case .azul: return loc("Azul")
        case .verde: return loc("Verde")
        case .naranja: return loc("Naranja")
        }
    }

    /// El elegido (se lee directamente para que Color.brand siempre esté al día)
    static var current: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accentChoice") ?? "") ?? .rojo
    }
}

/// Preferencias de diseño y gestos (Ajustes › Personalización)
struct DesignPrefs: Codable, Equatable {
    /// Todas las pestañas en el orden elegido
    var tabOrder: [AppTab] = [.queue, .nowPlaying, .albums, .artists, .genres, .lists, .search, .settings]
    /// Pestañas ocultas
    var hiddenTabs: [AppTab] = [.artists, .genres]
    var tabBarAtTop = false
    var showTabLabels = true
    var swipeChangesTab = true
    var swipeLeftGoesBack = true
    var swipeDownGoesBack = true
    var showMiniPlayer = true
    var tintedPlayer = true
    var tapArtworkForLyrics = true
    var albumColumns = 3
    var largeTitles = true

    init() {}

    // Lee con valores por defecto lo que falte (para versiones futuras)
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DesignPrefs()
        tabOrder = (try? c.decode([AppTab].self, forKey: .tabOrder)) ?? d.tabOrder
        hiddenTabs = (try? c.decode([AppTab].self, forKey: .hiddenTabs)) ?? d.hiddenTabs
        tabBarAtTop = (try? c.decode(Bool.self, forKey: .tabBarAtTop)) ?? d.tabBarAtTop
        showTabLabels = (try? c.decode(Bool.self, forKey: .showTabLabels)) ?? d.showTabLabels
        swipeChangesTab = (try? c.decode(Bool.self, forKey: .swipeChangesTab)) ?? d.swipeChangesTab
        swipeLeftGoesBack = (try? c.decode(Bool.self, forKey: .swipeLeftGoesBack)) ?? d.swipeLeftGoesBack
        swipeDownGoesBack = (try? c.decode(Bool.self, forKey: .swipeDownGoesBack)) ?? d.swipeDownGoesBack
        showMiniPlayer = (try? c.decode(Bool.self, forKey: .showMiniPlayer)) ?? d.showMiniPlayer
        tintedPlayer = (try? c.decode(Bool.self, forKey: .tintedPlayer)) ?? d.tintedPlayer
        tapArtworkForLyrics = (try? c.decode(Bool.self, forKey: .tapArtworkForLyrics)) ?? d.tapArtworkForLyrics
        albumColumns = (try? c.decode(Int.self, forKey: .albumColumns)) ?? d.albumColumns
        largeTitles = (try? c.decode(Bool.self, forKey: .largeTitles)) ?? d.largeTitles
        // Si aparece una pestaña nueva en una versión futura, se añade al final
        for tab in AppTab.allCases where !tabOrder.contains(tab) { tabOrder.append(tab) }
    }

    /// Pestañas que se ven, en orden (Ajustes siempre está)
    var visibleTabs: [AppTab] {
        tabOrder.filter { $0 == .settings || !hiddenTabs.contains($0) }
    }
}

@MainActor
@Observable
final class AppSettings {
    private(set) var prefs: DesignPrefs
    private(set) var accent: AccentChoice = AccentChoice.current

    init() {
        if let data = UserDefaults.standard.data(forKey: "designPrefs"),
           let saved = try? JSONDecoder().decode(DesignPrefs.self, from: data) {
            prefs = saved
        } else {
            prefs = DesignPrefs()
        }
    }

    func update(_ change: (inout DesignPrefs) -> Void) {
        var p = prefs
        change(&p)
        guard p != prefs else { return }
        prefs = p
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: "designPrefs")
        }
    }

    func binding<T>(_ keyPath: WritableKeyPath<DesignPrefs, T>) -> Binding<T> {
        Binding(get: { self.prefs[keyPath: keyPath] },
                set: { value in self.update { $0[keyPath: keyPath] = value } })
    }

    func setAccent(_ choice: AccentChoice) {
        UserDefaults.standard.set(choice.rawValue, forKey: "accentChoice")
        accent = choice
    }

    func setTab(_ tab: AppTab, visible: Bool) {
        guard tab != .settings else { return }
        update { p in
            p.hiddenTabs.removeAll { $0 == tab }
            if !visible { p.hiddenTabs.append(tab) }
        }
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        update { $0.tabOrder.move(fromOffsets: source, toOffset: destination) }
    }

    func reset() {
        update { $0 = DesignPrefs() }
        setAccent(.rojo)
    }
}
