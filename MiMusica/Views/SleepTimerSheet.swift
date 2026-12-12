import SwiftUI

/// Temporizador para dormir: por minutos, al acabar la canción o tras varias canciones
struct SleepTimerSheet: View {
    @Environment(PlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var songCount = 3

    private let minuteOptions = [5, 10, 15, 20, 30, 45, 60, 90, 120]

    var body: some View {
        NavigationStack {
            List {
                if player.sleepTimerActive {
                    Section {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            HStack {
                                Image(systemName: "moon.zzz.fill").foregroundStyle(.tint)
                                Text(statusText(now: context.date))
                                Spacer()
                            }
                        }
                        Button("Cancelar temporizador", role: .destructive) {
                            player.cancelSleepTimer()
                            dismiss()
                        }
                    }
                }

                Section("Parar dentro de…") {
                    ForEach(minuteOptions, id: \.self) { minutes in
                        Button {
                            player.setSleepTimer(minutes: minutes)
                            dismiss()
                        } label: {
                            Text(verbatim: minutes < 60 ? loc("%lld minutos", minutes)
                                 : minutes % 60 == 0 ? "\(minutes / 60) h" : loc("%lld h %lld min", minutes / 60, minutes % 60))
                                .foregroundStyle(.primary)
                        }
                    }
                }

                Section("Parar por canciones") {
                    Button {
                        player.setSleepAfterSongs(1)
                        dismiss()
                    } label: {
                        Text("Al acabar la canción actual").foregroundStyle(.primary)
                    }
                    Stepper("Tras \(songCount) canciones", value: $songCount, in: 2...50)
                    Button("Parar tras \(songCount) canciones") {
                        player.setSleepAfterSongs(songCount)
                        dismiss()
                    }
                }

                Section {
                    Toggle("Bajar el volumen poco a poco al final", isOn: Binding(
                        get: { player.sleepFadeOut },
                        set: { player.setSleepFadeOut($0) }
                    ))
                } footer: {
                    Text("Los últimos 15 segundos la música se va apagando en vez de cortarse de golpe.")
                }
            }
            .navigationTitle("Temporizador")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func statusText(now: Date) -> String {
        if let end = player.sleepEnd {
            let remaining = max(0, end.timeIntervalSince(now))
            return loc("Se parará dentro de %@", remaining.mmss)
        }
        if let left = player.sleepSongsLeft {
            return left == 1 ? loc("Se parará al acabar esta canción") : loc("Se parará tras %lld canciones", left)
        }
        return ""
    }
}
