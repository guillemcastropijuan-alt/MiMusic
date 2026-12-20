import SwiftUI

/// Estilos de diseño completos: de un toque cambian color, fondo, modo, títulos,
/// cuadrícula y barra para parecerse a otras apps. No tocan qué pestañas tienes.
enum StylePreset: String, CaseIterable, Identifiable {
    case original, spotify, appleMusic, musicolet, minimal

    var id: String { rawValue }

    var name: String {
        switch self {
        case .original: return loc("Original")
        case .spotify: return loc("Tipo Spotify")
        case .appleMusic: return loc("Tipo Apple Music")
        case .musicolet: return loc("Tipo Musicolet")
        case .minimal: return loc("Minimalista")
        }
    }

    var subtitle: String {
        switch self {
        case .original: return loc("El diseño de My Music")
        case .spotify: return loc("Oscuro, verde, carátulas grandes")
        case .appleMusic: return loc("Claro, rojo, títulos grandes")
        case .musicolet: return loc("Pestañas arriba, compacto")
        case .minimal: return loc("Gris, sin nombres en la barra")
        }
    }

    var accent: AccentChoice {
        switch self {
        case .original, .appleMusic: return .rojo
        case .spotify: return .verde
        case .musicolet: return .cian
        case .minimal: return .grafito
        }
    }

    /// Colores para la miniatura (fondo, barra)
    var previewBackground: Color {
        switch self {
        case .spotify: return Color(white: 0.08)
        case .minimal: return Color(white: 0.14)
        default: return Color(white: 0.97)
        }
    }

    func apply(to prefs: inout DesignPrefs) {
        let d = DesignPrefs()
        switch self {
        case .original:
            prefs.colorMode = d.colorMode
            prefs.albumColumns = d.albumColumns
            prefs.largeTitles = d.largeTitles
            prefs.tintedPlayer = d.tintedPlayer
            prefs.showTabLabels = d.showTabLabels
            prefs.tabBarAtTop = d.tabBarAtTop
        case .spotify:
            prefs.colorMode = "dark"
            prefs.albumColumns = 2
            prefs.largeTitles = true
            prefs.tintedPlayer = true
            prefs.showTabLabels = true
            prefs.tabBarAtTop = false
        case .appleMusic:
            prefs.colorMode = "system"
            prefs.albumColumns = 2
            prefs.largeTitles = true
            prefs.tintedPlayer = true
            prefs.showTabLabels = true
            prefs.tabBarAtTop = false
        case .musicolet:
            prefs.colorMode = "system"
            prefs.albumColumns = 3
            prefs.largeTitles = false
            prefs.tintedPlayer = false
            prefs.showTabLabels = true
            prefs.tabBarAtTop = true
        case .minimal:
            prefs.colorMode = "dark"
            prefs.albumColumns = 3
            prefs.largeTitles = false
            prefs.tintedPlayer = false
            prefs.showTabLabels = false
            prefs.tabBarAtTop = false
        }
        prefs.backgroundTint = nil
    }
}

/// Fila de tarjetas para elegir estilo (arriba de Personalización)
struct StylePicker: View {
    @Environment(AppSettings.self) private var design
    @AppStorage("stylePreset") private var current = StylePreset.original.rawValue

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(StylePreset.allCases) { style in
                    Button {
                        withAnimation(.snappy) {
                            current = style.rawValue
                            AppBackground.apply(nil)
                            design.update { style.apply(to: &$0) }
                            design.setAccent(style.accent)
                        }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    } label: {
                        card(style)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .blocksTabSwipe()
    }

    private func card(_ style: StylePreset) -> some View {
        let selected = current == style.rawValue
        let dark = style == .spotify || style == .minimal
        return VStack(alignment: .leading, spacing: 8) {
            // Miniatura: cuadrícula de carátulas y barra
            ZStack(alignment: style == .musicolet ? .top : .bottom) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(style.previewBackground)
                VStack(spacing: 4) {
                    let cols = style == .spotify || style == .appleMusic ? 2 : 3
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 4) {
                            ForEach(0..<cols, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(style.accent.color.opacity(dark ? 0.55 : 0.35))
                                    .aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
                .padding(style == .musicolet ? .top : .bottom, 16)
                .padding([.horizontal], 8)
                .frame(maxHeight: .infinity, alignment: style == .musicolet ? .bottom : .top)
                .padding(.vertical, 6)
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle()
                            .fill(i == 1 ? style.accent.color : (dark ? Color.white : Color.black).opacity(0.25))
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.vertical, 5)
            }
            .frame(width: 104, height: 120)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? style.accent.color : Color.secondary.opacity(0.25), lineWidth: selected ? 2.5 : 1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: style.name).font(.footnote.weight(.semibold))
                Text(verbatim: style.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(width: 104, alignment: .leading)
        }
    }
}
