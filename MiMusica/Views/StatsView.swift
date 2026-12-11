import SwiftUI

/// Más escuchadas: semana, mes, año o siempre, con flechas para ir a periodos anteriores
struct StatsView: View {
    @Environment(StatsStore.self) private var stats
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var period: StatsStore.Period = .month
    @State private var offset = 0
    @State private var songForPlaylist: Song?

    var body: some View {
        let summary = stats.summary(period: period, offset: offset, songs: library.songs)
        let topSongs = summary.topSongs.map(\.song)

        List {
            Section {
                Picker("Periodo", selection: $period) {
                    ForEach(StatsStore.Period.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                HStack {
                    if period != .all {
                        Button { offset += 1 } label: {
                            Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                        }
                    }
                    Spacer()
                    Text(stats.title(for: period, offset: offset)).font(.headline)
                    Spacer()
                    if period != .all {
                        Button { offset -= 1 } label: {
                            Image(systemName: "chevron.right").font(.title3.weight(.semibold))
                        }
                        .disabled(offset == 0)
                    }
                }
                .buttonStyle(.borderless)

                HStack(spacing: 10) {
                    StatTile(value: "\(summary.plays)", label: "escuchas")
                    StatTile(value: "\(summary.minutes)", label: "minutos")
                    StatTile(value: "\(summary.uniqueSongs)", label: "canciones")
                }
                .listRowSeparator(.hidden)
            }

            if summary.plays == 0 {
                Section {
                    ContentUnavailableView("Sin escuchas en este periodo",
                                           systemImage: "chart.bar",
                                           description: Text("Una canción cuenta cuando escuchas al menos la mitad."))
                }
            } else {
                if !summary.topArtists.isEmpty {
                    Section("Artistas más escuchados") {
                        ForEach(Array(summary.topArtists.prefix(5).enumerated()), id: \.element.id) { i, artist in
                            HStack {
                                Text("\(i + 1)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.tint)
                                    .frame(width: 28, alignment: .leading)
                                Text(artist.name).lineLimit(1)
                                Spacer()
                                Text("\(artist.count) escuchas").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Canciones más escuchadas") {
                    PlayShuffleButtons(songs: topSongs)
                        .listRowSeparator(.hidden)
                    ForEach(Array(summary.topSongs.enumerated()), id: \.element.id) { i, item in
                        Button { player.play(topSongs, startAt: i) } label: {
                            HStack(spacing: 10) {
                                Text("\(i + 1)")
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, alignment: .leading)
                                SongRow(song: item.song)
                                Text("\(item.count)×")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            SongMenuItems(song: item.song, onAddToPlaylist: { songForPlaylist = item.song })
                        }
                    }
                }
            }
        }
        .navigationTitle("Más escuchadas")
        .onChange(of: period) { _, _ in offset = 0 }
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.pink.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
