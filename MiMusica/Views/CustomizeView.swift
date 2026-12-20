import SwiftUI

/// Ajustes › Personalización: pestañas, barra, gestos, reproductor y aspecto
struct CustomizeView: View {
    @Environment(AppSettings.self) private var design
    /// Apartado que se ha quedado sin forma de entrar
    @State private var lockedItem: LibraryItem?
    @AppStorage("timeRightOnLeft") private var timeLeft = false
    @AppStorage("scrollerOnLeft") private var scrollerLeft = false

    var body: some View {
        let prefs = design.prefs

        List {
            Section {
                StylePicker()
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .reportsScrollTop()
            } header: {
                Text("Estilo")
            } footer: {
                Text("Cambia de golpe el color, el modo, la cuadrícula y la barra. Luego puedes retocar cada cosa abajo.")
            }

            // Pestañas: mostrar/ocultar y ordenar arrastrando
            Section {
                ForEach(prefs.tabOrder) { tab in
                    HStack(spacing: 12) {
                        Image(systemName: tab.icon)
                            .font(.body.weight(.medium))
                            .foregroundStyle(design.accent.color)
                            .frame(width: 28)
                        Text(tab.title)
                        Spacer()
                        if tab == .settings {
                            Text("Siempre").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Toggle("", isOn: Binding(
                                get: { !design.prefs.hiddenTabs.contains(tab) },
                                set: { visible in
                                    design.setTab(tab, visible: visible)
                                    checkLocked(LibraryItem.allCases.first { $0.tab == tab })
                                }
                            ))
                            .labelsHidden()
                        }
                    }
                    .reportsScrollTop()
                }
                .onMove { design.moveTabs(from: $0, to: $1) }
            } header: {
                Text("Pestañas")
            } footer: {
                Text("Activa las que quieras ver y arrastra ☰ para cambiar el orden. Con menos pestañas, los iconos son más grandes.")
            }
            .environment(\.editMode, .constant(.active))

            // Qué sale dentro de Biblioteca › Explorar
            Section {
                ForEach(LibraryItem.allCases) { item in
                    Toggle(item.name, isOn: Binding(
                        get: { design.prefs.showsInLibrary(item) },
                        set: { visible in
                            design.setLibrary(item, visible: visible)
                            checkLocked(item)
                        }
                    ))
                }
            } header: {
                Text("Apartados dentro de Biblioteca")
            } footer: {
                Text("Por ejemplo, si ya tienes Álbumes en la barra, puedes quitarlo de Biblioteca para no tenerlo repetido.")
            }

            Section("Barra de pestañas") {
                Picker("Posición", selection: design.binding(\.tabBarAtTop)) {
                    Text("Abajo").tag(false)
                    Text("Arriba").tag(true)
                }
                .id(design.accent) // el color se actualiza al momento
                .pickerStyle(.segmented)
                Toggle("Mostrar los nombres", isOn: design.binding(\.showTabLabels))
            }

            Section {
                Toggle("Títulos grandes", isOn: design.binding(\.largeTitles))
            } footer: {
                Text("El nombre de cada apartado (Álbumes, Biblioteca, Buscar, Ajustes) sale grande arriba a la izquierda y se hace pequeño al bajar. Desactivado, sale siempre pequeño y centrado, y cabe más contenido.")
            }

            Section {
                Toggle("Deslizar a los lados para cambiar de apartado", isOn: design.binding(\.swipeChangesTab))
                Toggle("Deslizar hacia abajo para volver atrás", isOn: design.binding(\.swipeDownGoesBack))
            } header: {
                Text("Gestos")
            } footer: {
                Text("Hacia abajo vuelve a la pantalla anterior del mismo apartado (por ejemplo, de un álbum a todos los álbumes). Funciona estando arriba del todo de la lista.")
            }

            Section("Reproductor") {
                Toggle("Fondo del color de la carátula", isOn: design.binding(\.tintedPlayer))
                Toggle("Tiempo que queda a la izquierda", isOn: $timeLeft)
                Picker("Al tocar la carátula", selection: design.binding(\.artworkTap)) {
                    ForEach(ArtworkTapAction.allCases) { action in
                        Text(verbatim: action.name).tag(action)
                    }
                }
                .id(design.accent) // el color se actualiza al momento
                Toggle("Mini reproductor", isOn: design.binding(\.showMiniPlayer))
            }

            Section {
                ForEach(SearchPlace.allCases) { place in
                    Picker(selection: Binding(
                        get: { !design.prefs.searchShown(place) ? 0 : (design.prefs.searchAtBottom(place) ? 2 : 1) },
                        set: { v in design.update { p in
                            p.searchHidden.removeAll { $0 == place.rawValue }
                            if v == 0 { p.searchHidden.append(place.rawValue) }
                            else { p.searchBottom[place.rawValue] = (v == 2) }
                        } }
                    )) {
                        Text("No").tag(0)
                        Text("Arriba").tag(1)
                        Text("Abajo").tag(2)
                    } label: {
                        Text(verbatim: place.name)
                    }
                    .id(design.accent) // el color se actualiza al momento
                }
            } header: {
                Text("Barra de búsqueda")
            } footer: {
                Text("Elige en cada sitio si quieres buscador y si va arriba o abajo. Siempre se queda fijo, aunque bajes por la lista.")
            }

            Section("Letras") {
                LyricsAppearanceControls()
                    .padding(.vertical, 6)
            }

            Section("Aspecto") {
                // Oscuro, claro o lo que tenga el iPhone
                Picker("Modo", selection: design.binding(\.colorMode)) {
                    Text("Automático").tag("system")
                    Text("Oscuro").tag("dark")
                    Text("Claro").tag("light")
                }
                .pickerStyle(.segmented)
                .id(design.accent) // el color se actualiza al momento

                // Color del fondo de toda la app
                VStack(alignment: .leading, spacing: 10) {
                    Text("Fondo")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 12) {
                        Button { setBackground(nil) } label: {
                            Circle()
                                .fill(Color(white: 0.5).opacity(0.25))
                                .overlay(Circle().strokeBorder(Color.secondary, lineWidth: 1.5))
                                .frame(width: 34, height: 34)
                                .overlay {
                                    if design.prefs.backgroundTint == nil {
                                        Image(systemName: "checkmark").font(.caption.weight(.bold))
                                    } else {
                                        Image(systemName: "slash.circle").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        ForEach(AccentChoice.allCases) { choice in
                            Button { setBackground(choice) } label: {
                                Circle()
                                    .fill(choice.color.opacity(0.45))
                                    .overlay(Circle().fill(Color.black.opacity(0.35)))
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if design.prefs.backgroundTint == choice.rawValue {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Color")
                    // 17 colores en cuadrícula
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 12) {
                        ForEach(AccentChoice.allCases) { choice in
                            Button { design.setAccent(choice) } label: {
                                Circle()
                                    .fill(choice.color)
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if design.accent == choice {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.name)
                        }
                    }
                    Text(verbatim: design.accent.name)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                Picker("Columnas de álbumes", selection: design.binding(\.albumColumns)) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                }
                .id(design.accent) // el color se actualiza al momento
                Picker("Barra para bajar rápido en Álbumes", selection: $scrollerLeft) {
                    Text("Derecha").tag(false)
                    Text("Izquierda").tag(true)
                }
            }

            Section {
                Button("Volver al diseño original", role: .destructive) { design.reset() }
            }
        }
        .alert(lockedItem.map { loc("No podrás entrar en %@", $0.name) } ?? "",
               isPresented: Binding(get: { lockedItem != nil }, set: { if !$0 { lockedItem = nil } })) {
            Button("Dejarlo cerrado", role: .cancel) { lockedItem = nil }
            Button("Mostrar en Biblioteca") {
                if let item = lockedItem { design.setLibrary(item, visible: true) }
                lockedItem = nil
            }
        } message: {
            Text("No está en la barra de pestañas ni dentro de Biblioteca. Para volver a verlo, activa alguna de las dos opciones aquí en Personalización.")
        }
        .navigationTitle("Personalización")
        .swipeBackEnabled()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func setBackground(_ choice: AccentChoice?) {
        AppBackground.apply(choice)
        design.update { $0.backgroundTint = choice?.rawValue }
    }

    private func checkLocked(_ item: LibraryItem?) {
        guard let item, design.prefs.isUnreachable(item) else { return }
        lockedItem = item
    }
}
