import SwiftUI

/// Estilos de diseño completos: cada uno cambia TODA la interfaz (barra de pestañas,
/// mini reproductor, Sonando, filas, cuadrícula, letra) además de los colores.
/// No tocan qué pestañas tienes ni su orden.
extension Skin {
    var subtitle: String {
        switch self {
        case .original: return loc("El diseño de My Music")
        case .spotify: return loc("Oscuro, verde, botón blanco grande")
        case .appleMusic: return loc("Cristal, barra flotante, rojo")
        case .musicolet: return loc("Pestañas de texto arriba, compacto")
        case .vinyl: return loc("Discos que giran, todo redondo")
        }
    }

    var accent: AccentChoice {
        switch self {
        case .original, .appleMusic: return .rojo
        case .spotify: return .verde
        case .musicolet: return .naranja
        case .vinyl: return .morado
        }
    }

    /// Lo que cambia además del diseño en sí
    func apply(to prefs: inout DesignPrefs) {
        let d = DesignPrefs()
        prefs.skin = self
        prefs.backgroundTint = nil
        // Las pestañas de la app en la que se inspira (Original vuelve a las de siempre)
        if let layout = tabLayout {
            prefs.tabOrder = layout.order + AppTab.allCases.filter { !layout.order.contains($0) }
            prefs.hiddenTabs = AppTab.allCases.filter { !layout.visible.contains($0) && $0 != .settings }
        } else {
            prefs.tabOrder = d.tabOrder
            prefs.hiddenTabs = d.hiddenTabs
        }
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
            prefs.colorMode = "dark"
            prefs.albumColumns = 3
            prefs.largeTitles = false
            prefs.tintedPlayer = true
            prefs.showTabLabels = true
            prefs.tabBarAtTop = true
        case .vinyl:
            prefs.colorMode = "system"
            prefs.albumColumns = 3
            prefs.largeTitles = true
            prefs.tintedPlayer = true
            prefs.showTabLabels = false
            prefs.tabBarAtTop = false
        }
    }
}

/// Un diseño guardado: todo Personalización tal y como estaba
struct SavedDesign: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var prefs: DesignPrefs
    var accent: String
    var timeLeft: Bool
    var created = Date()
}

@MainActor
enum SavedDesigns {
    private static let key = "savedDesigns"

    static func load() -> [SavedDesign] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([SavedDesign].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [SavedDesign]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Arriba de Personalización: los estilos y tus diseños guardados
struct StylePicker: View {
    @Environment(AppSettings.self) private var design
    @AppStorage("timeRightOnLeft") private var timeLeft = false
    @State private var saved: [SavedDesign] = SavedDesigns.load()
    @State private var naming = false
    @State private var renaming: SavedDesign?
    @State private var deleting: SavedDesign?

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Skin.allCases) { skin in
                        Button { applySkin(skin) } label: {
                            SkinCard(skin: skin, selected: design.prefs.skin == skin)
                                .overlay(alignment: .topTrailing) {
                                    if skin != .original { PlusBadge().padding(6) }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .blocksTabSwipe()
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .reportsScrollTop()
        } header: {
            Text("Diseño")
        } footer: {
            Text("Cambia toda la interfaz: la barra de pestañas, el mini reproductor, la pantalla de Sonando, las listas y la cuadrícula. Luego puedes retocar cada cosa abajo.")
        }

        Section {
            ForEach(saved) { item in
                Button { applySaved(item) } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill((AccentChoice(rawValue: item.accent) ?? .rojo).color)
                            .frame(width: 26, height: 26)
                            .overlay(Image(systemName: "paintbrush.pointed.fill").font(.caption2).foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.name).foregroundStyle(.primary)
                            Text(verbatim: item.prefs.skin.name).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isCurrent(item) {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .contextMenu {
                    Button { overwrite(item) } label: {
                        Label("Guardar aquí el diseño actual", systemImage: "square.and.arrow.down")
                    }
                    Button { renaming = item } label: {
                        Label("Cambiar nombre", systemImage: "pencil")
                    }
                    Button(role: .destructive) { deleting = item } label: {
                        Label("Borrar", systemImage: "trash")
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { deleting = item } label: { Label("Borrar", systemImage: "trash") }
                }
            }
            Button {
                if saved.count < PlusStore.freeDesigns || PlusStore.shared.require() { naming = true }
            } label: {
                Label("Guardar el diseño actual", systemImage: "plus.circle.fill")
            }
            // Las hojas van en esta fila: puestas en la sección no llegaban a abrirse
            .sheet(isPresented: $naming) {
                NewPlaylistSheet(title: "Guardar diseño", placeholder: "Nombre del diseño",
                                 icon: "paintbrush.pointed.fill", buttonTitle: "Guardar",
                                 initialName: loc("Mi diseño %lld", saved.count + 1)) { name in
                    saveCurrent(named: name)
                }
            }
            .sheet(item: $renaming) { item in
                NewPlaylistSheet(title: "Cambiar nombre", placeholder: "Nombre del diseño",
                                 icon: "pencil", buttonTitle: "Guardar", initialName: item.name) { name in
                    let clean = name.trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty, let i = saved.firstIndex(where: { $0.id == item.id }) {
                        saved[i].name = clean
                        SavedDesigns.save(saved)
                    }
                }
            }
            .confirmationDialog(deleting.map { loc("¿Borrar «%@»?", $0.name) } ?? "",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    saved.removeAll { $0.id == deleting?.id }
                    SavedDesigns.save(saved)
                    deleting = nil
                }
            }
        } header: {
            Text("Mis diseños")
        } footer: {
            Text("Guarda cómo lo tienes todo (diseño, colores, pestañas, letra…) para volver a ponerlo de un toque. Mantén pulsado uno para cambiarle el nombre, actualizarlo o borrarlo.")
            if !PlusStore.shared.isPlus {
                Text("Sin Plus puedes guardar hasta 3.")
            }
        }
    }

    private func isCurrent(_ item: SavedDesign) -> Bool {
        item.prefs == design.prefs && item.accent == design.accent.rawValue
    }

    private func applySkin(_ skin: Skin) {
        guard skin == .original || PlusStore.shared.require() else { return }
        withAnimation(.snappy) {
            AppBackground.setSkin(skin)
            AppBackground.apply(nil)
            design.update { skin.apply(to: &$0) }
            design.setAccent(skin.accent)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func applySaved(_ item: SavedDesign) {
        let free = item.prefs.skin == .original && item.prefs.backgroundTint == nil
        guard free || PlusStore.shared.require() else { return }
        withAnimation(.snappy) {
            AppBackground.setSkin(item.prefs.skin)
            AppBackground.apply(item.prefs.backgroundTint.flatMap(AccentChoice.init(rawValue:)))
            design.update { $0 = item.prefs }
            design.setAccent(AccentChoice(rawValue: item.accent) ?? .rojo)
            timeLeft = item.timeLeft
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func snapshot(named name: String, id: UUID = UUID()) -> SavedDesign {
        SavedDesign(id: id, name: name, prefs: design.prefs, accent: design.accent.rawValue, timeLeft: timeLeft)
    }

    private func saveCurrent(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        saved.append(snapshot(named: clean.isEmpty ? loc("Mi diseño %lld", saved.count + 1) : clean))
        SavedDesigns.save(saved)
    }

    private func overwrite(_ item: SavedDesign) {
        guard let i = saved.firstIndex(of: item) else { return }
        saved[i] = snapshot(named: item.name, id: item.id)
        SavedDesigns.save(saved)
    }
}

/// Miniatura de cada diseño: un esquema de cómo se ve
private struct SkinCard: View {
    let skin: Skin
    let selected: Bool

    var body: some View {
        let accent = skin.accent.color
        let dark = skin == .spotify || skin == .musicolet
        let bg = dark ? Color(white: 0.08) : Color(white: 0.96)
        let fg = dark ? Color.white : Color.black
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(bg)
                VStack(spacing: 5) {
                    if skin == .musicolet { tabs(accent: accent, fg: fg) }
                    grid(fg: fg, accent: accent)
                    Spacer(minLength: 0)
                    mini(accent: accent, fg: fg)
                    if skin != .musicolet { tabs(accent: accent, fg: fg) }
                }
                .padding(7)
            }
            .frame(width: 104, height: 150)
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? accent : Color.secondary.opacity(0.25), lineWidth: selected ? 2.5 : 1)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: skin.name).font(.footnote.weight(.semibold))
                Text(verbatim: skin.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(width: 104, alignment: .leading)
        }
    }

    private func grid(fg: Color, accent: Color) -> some View {
        let cols = skin == .spotify || skin == .appleMusic ? 2 : 3
        let r: CGFloat = skin == .vinyl ? 30 : skin.albumCorner > 6 ? 4 : 1.5
        return VStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { _ in
                HStack(spacing: 4) {
                    ForEach(0..<cols, id: \.self) { i in
                        RoundedRectangle(cornerRadius: r)
                            .fill(i == 0 ? accent.opacity(0.6) : fg.opacity(0.18))
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mini(accent: Color, fg: Color) -> some View {
        switch skin.mini {
        case .pill:
            Capsule().fill(fg.opacity(0.14)).frame(height: 12).padding(.horizontal, 6)
        case .spotify:
            RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.7)).frame(height: 13)
        case .flat:
            Rectangle().fill(fg.opacity(0.12)).frame(height: 13)
                .overlay(alignment: .trailing) { Circle().fill(accent).frame(width: 9).padding(.trailing, 4) }
        case .round:
            Capsule().fill(fg.opacity(0.12)).frame(height: 14)
                .overlay(alignment: .leading) { Circle().fill(fg.opacity(0.7)).frame(width: 10).padding(.leading, 3) }
        case .card:
            RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.25)).frame(height: 13)
        }
    }

    @ViewBuilder
    private func tabs(accent: Color, fg: Color) -> some View {
        switch skin.tabBar {
        case .floating:
            Capsule().fill(fg.opacity(0.1)).frame(height: 12)
                .overlay {
                    HStack(spacing: 8) { ForEach(0..<4, id: \.self) { i in Circle().fill(i == 1 ? accent : fg.opacity(0.4)).frame(width: 5) } }
                }
        case .textUnderline:
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 1) {
                        RoundedRectangle(cornerRadius: 1).fill(i == 0 ? accent : fg.opacity(0.35)).frame(width: 18, height: 3)
                        Rectangle().fill(i == 0 ? accent : .clear).frame(width: 18, height: 1.5)
                    }
                }
                Spacer(minLength: 0)
            }
        case .dots:
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(spacing: 2) {
                        Circle().fill(i == 1 ? accent : fg.opacity(0.4)).frame(width: 6)
                        Circle().fill(i == 1 ? accent : .clear).frame(width: 2.5)
                    }
                }
            }
        case .bar, .spotify:
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i == 1 ? (skin.tabBar == .spotify ? fg : accent) : fg.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
        }
    }
}
