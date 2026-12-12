import SwiftUI

/// Ecualizador de 10 bandas con preajustes
struct EqualizerView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(Router.self) private var router

    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        let settings = player.eqSettings

        List {
            Section {
                Toggle("Activar ecualizador", isOn: Binding(
                    get: { settings.enabled },
                    set: { value in
                        var s = settings
                        s.enabled = value
                        player.setEQ(s)
                    }
                ))
                .reportsScrollTop()
                Picker("Preajuste", selection: Binding(
                    get: { settings.preset },
                    set: { name in
                        guard let preset = EQSettings.presets.first(where: { $0.name == name }) else { return }
                        var s = settings
                        s.preset = name
                        s.gains = preset.gains
                        s.enabled = true
                        player.setEQ(s)
                    }
                )) {
                    ForEach(EQSettings.presets, id: \.name) { preset in
                        Text(ui: preset.name).tag(preset.name)
                    }
                    if !EQSettings.presets.contains(where: { $0.name == settings.preset }) {
                        Text(ui: settings.preset).tag(settings.preset)
                    }
                }
            }

            Section {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        VStack(spacing: 6) {
                            Text(String(format: "%+.0f", settings.gains[i]))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            VerticalSlider(value: Binding(
                                get: { settings.gains[i] },
                                set: { value in
                                    var s = settings
                                    s.gains[i] = value
                                    s.preset = "Personalizado"
                                    s.enabled = true
                                    player.setEQ(s)
                                }
                            ), range: -12...12)
                            .frame(height: 220)
                            // Todas las frecuencias en una sola línea, a la misma altura
                            Text(labels[i])
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 8)
                .blocksTabSwipe()
                .opacity(settings.enabled ? 1 : 0.4)
                // Menos margen a los lados: más sitio para las 10 bandas
                .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
            } header: {
                Text("Bandas (dB)")
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Preamplificador")
                        Spacer()
                        Text(String(format: "%+.1f dB", settings.preamp))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { Double(settings.preamp) },
                        set: { value in
                            var s = settings
                            s.preamp = Float((value * 2).rounded() / 2)
                            player.setEQ(s)
                        }
                    ), in: -12...6, onEditingChanged: { router.isDraggingControl = $0 })
                }
                Button("Poner todo a 0") {
                    var s = settings
                    s.gains = Array(repeating: 0, count: 10)
                    s.preamp = 0
                    s.preset = "Plano"
                    player.setEQ(s)
                }
            } footer: {
                Text("Si subes mucho las bandas y se oye distorsionado, baja un poco el preamplificador.")
            }
        }
        .navigationTitle("Ecualizador")
        .swipeBackEnabled()
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Deslizador vertical sencillo (arrastra arriba/abajo)
struct VerticalSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    @Environment(Router.self) private var router

    var body: some View {
        GeometryReader { geo in
            let span = range.upperBound - range.lowerBound
            let fraction = CGFloat((value - range.lowerBound) / span)
            let height = geo.size.height
            let knobY = height * (1 - fraction)
            let zeroY = height * (1 - CGFloat((0 - range.lowerBound) / span))

            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 5)
                    .frame(maxHeight: .infinity)
                // Relleno desde el 0 hasta el valor
                Rectangle()
                    .fill(Color.brand)
                    .frame(width: 5, height: abs(knobY - zeroY))
                    .offset(y: min(knobY, zeroY))
                Circle()
                    .fill(Color.white)
                    .shadow(radius: 2)
                    .frame(width: 22, height: 22)
                    .offset(y: knobY - 11)
            }
            .frame(width: geo.size.width)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        // Mover una banda no debe contar como deslizar hacia abajo para volver
                        router.isDraggingControl = true
                        let y = min(max(0, drag.location.y), height)
                        let raw = range.lowerBound + Float(1 - y / height) * span
                        value = (raw * 2).rounded() / 2
                    }
                    .onEnded { _ in
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            router.isDraggingControl = false
                        }
                    }
            )
        }
    }
}
