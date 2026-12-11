import SwiftUI

/// Ajustes › Personalización: pestañas, barra, gestos, reproductor y aspecto
struct CustomizeView: View {
    @Environment(AppSettings.self) private var design

    var body: some View {
        let prefs = design.prefs

        List {
            // Pestañas: mostrar/ocultar y ordenar arrastrando
            Section {
                ForEach(prefs.tabOrder) { tab in
                    HStack(spacing: 12) {
                        Image(systemName: tab.icon)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.brand)
                            .frame(width: 28)
                        Text(tab.title)
                        Spacer()
                        if tab == .settings {
                            Text("Siempre").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Toggle("", isOn: Binding(
                                get: { !design.prefs.hiddenTabs.contains(tab) },
                                set: { design.setTab(tab, visible: $0) }
                            ))
                            .labelsHidden()
                        }
                    }
                }
                .onMove { design.moveTabs(from: $0, to: $1) }
            } header: {
                Text("Pestañas")
            } footer: {
                Text("Activa las que quieras ver y arrastra ☰ para cambiar el orden. Con menos pestañas, los iconos son más grandes. Artistas y Géneros también están siempre dentro de Biblioteca.")
            }
            .environment(\.editMode, .constant(.active))

            Section("Barra de pestañas") {
                Picker("Posición", selection: design.binding(\.tabBarAtTop)) {
                    Text("Abajo").tag(false)
                    Text("Arriba").tag(true)
                }
                .pickerStyle(.segmented)
                Toggle("Mostrar los nombres", isOn: design.binding(\.showTabLabels))
                Toggle("Títulos grandes", isOn: design.binding(\.largeTitles))
            }

            Section {
                Toggle("Deslizar para cambiar de pestaña", isOn: design.binding(\.swipeChangesTab))
                Toggle("Deslizar a la derecha para volver atrás", isOn: design.binding(\.swipeLeftGoesBack))
                Toggle("Deslizar hacia abajo para volver", isOn: design.binding(\.swipeDownGoesBack))
            } header: {
                Text("Gestos")
            } footer: {
                Text("Derecha: vuelve atrás dentro del apartado y, al llegar al principio, pasa al apartado anterior. Izquierda: apartado siguiente. Abajo: funciona en Sonando, Cola y dentro de un álbum (estando arriba del todo).")
            }

            Section("Reproductor") {
                Toggle("Fondo del color de la carátula", isOn: design.binding(\.tintedPlayer))
                Toggle("Tocar la carátula para ver la letra", isOn: design.binding(\.tapArtworkForLyrics))
                Toggle("Mini reproductor", isOn: design.binding(\.showMiniPlayer))
            }

            Section("Aspecto") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Color")
                    HStack(spacing: 0) {
                        ForEach(AccentChoice.allCases) { choice in
                            Button { design.setAccent(choice) } label: {
                                Circle()
                                    .fill(choice.color)
                                    .frame(width: 32, height: 32)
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
                }
                .padding(.vertical, 4)
                Picker("Columnas de álbumes", selection: design.binding(\.albumColumns)) {
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("4").tag(4)
                }
            }

            Section {
                Button("Volver al diseño original", role: .destructive) { design.reset() }
            }
        }
        .navigationTitle("Personalización")
        .navigationBarTitleDisplayMode(.inline)
    }
}
