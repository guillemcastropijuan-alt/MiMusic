import SwiftUI

/// Más reproducidas: semana, mes, año o siempre.
/// Toca el título del periodo para elegir año → mes → semana directamente.
struct StatsView: View {
    @Environment(StatsStore.self) private var stats
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerManager.self) private var player
    @State private var selected: StatsStore.StatsRange?
    @State private var showPicker = false
    @State private var songForPlaylist: Song?

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        let range = selected ?? stats.range(kind: .month)
        let summary = stats.summary(range: range, songs: library.songs,
                                    splitArtists: library.splitArtists)
        let topSongs = summary.topSongs.map(\.song)

        List {
            Section {
                Picker("Periodo", selection: Binding(
                    get: { range.kind },
                    set: { selected = stats.range(kind: $0) }
                )) {
                    ForEach(StatsStore.Period.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                .reportsScrollTop()

                HStack {
                    if range.kind != .all {
                        Button { selected = stats.shifted(range, by: -1) } label: {
                            Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                        }
                    }
                    Spacer()
                    Button { showPicker = true } label: {
                        HStack(spacing: 4) {
                            Text(stats.title(range)).font(.headline)
                            Image(systemName: "chevron.down").font(.caption.weight(.bold))
                        }
                    }
                    .foregroundStyle(.primary)
                    Spacer()
                    if range.kind != .all {
                        Button { selected = stats.shifted(range, by: 1) } label: {
                            Image(systemName: "chevron.right").font(.title3.weight(.semibold))
                        }
                        .disabled(stats.isCurrentOrFuture(range))
                    }
                }
                .buttonStyle(.borderless)

                // Tarjeta resumen (estilo "wrapped")
                VStack(alignment: .leading, spacing: 14) {
                    Text(stats.title(range).uppercased())
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(alignment: .top, spacing: 0) {
                        StatTile(value: "\(summary.minutes)", label: "minutos")
                        StatTile(value: "\(summary.plays)", label: "escuchas")
                        StatTile(value: "\(summary.uniqueSongs)", label: "canciones")
                    }
                    if let top = summary.topSongs.first {
                        HStack(spacing: 10) {
                            ArtworkView(song: top.song, size: 44, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Tu canción nº 1").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                                Text(top.song.title).font(.subheadline.bold()).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text("\(top.count)×").font(.headline.monospacedDigit())
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.15)))
                    }
                }
                .foregroundStyle(.white)
                .padding(16)
                .background(
                    LinearGradient(colors: [.pink, .purple, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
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
                                RankBadge(rank: i + 1)
                                Text(artist.name).font(.body.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text("\(artist.count) escuchas").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Canciones más escuchadas") {
                    PlayShuffleButtons(songs: topSongs, name: "Más reproducidas")
                        .listRowSeparator(.hidden)
                    ForEach(Array(summary.topSongs.enumerated()), id: \.element.id) { i, item in
                        Button { player.play(topSongs, startAt: i, from: "Más reproducidas") } label: {
                            HStack(spacing: 10) {
                                RankBadge(rank: i + 1)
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
        .navigationTitle("Más reproducidas")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPicker) {
            PeriodPickerSheet { selected = $0 }
        }
        .sheet(item: $songForPlaylist) { song in
            AddToPlaylistSheet(songIDs: [song.id])
        }
    }
}

/// Selector rápido: años → meses → semanas, con las escuchas de cada periodo
struct PeriodPickerSheet: View {
    let onSelect: (StatsStore.StatsRange) -> Void
    @Environment(StatsStore.self) private var stats
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PeriodRow(title: "Desde siempre", count: stats.events.count, bold: true) {
                        choose(stats.range(kind: .all))
                    }
                }
                Section("Años") {
                    ForEach(stats.years()) { year in
                        NavigationLink {
                            MonthsList(year: year.range, onChoose: choose)
                        } label: {
                            PeriodLabel(title: stats.title(year.range), count: year.count)
                        }
                    }
                }
            }
            .navigationTitle("Elegir periodo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }

    private func choose(_ range: StatsStore.StatsRange) {
        onSelect(range)
        dismiss()
    }
}

private struct MonthsList: View {
    let year: StatsStore.StatsRange
    let onChoose: (StatsStore.StatsRange) -> Void
    @Environment(StatsStore.self) private var stats

    var body: some View {
        List {
            Section {
                PeriodRow(title: "Todo \(stats.title(year))",
                          count: stats.months(in: year).reduce(0) { $0 + $1.count },
                          bold: true) {
                    onChoose(year)
                }
            }
            Section("Meses") {
                ForEach(stats.months(in: year)) { month in
                    NavigationLink {
                        WeeksList(month: month.range, onChoose: onChoose)
                    } label: {
                        PeriodLabel(title: stats.shortTitle(month.range), count: month.count)
                    }
                }
            }
        }
        .navigationTitle(stats.title(year))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeeksList: View {
    let month: StatsStore.StatsRange
    let onChoose: (StatsStore.StatsRange) -> Void
    @Environment(StatsStore.self) private var stats

    var body: some View {
        let monthCount = stats.months(in: stats.range(kind: .year, containing: month.start))
            .first(where: { $0.range == month })?.count ?? 0

        List {
            Section {
                PeriodRow(title: "Todo \(stats.shortTitle(month).lowercased())", count: monthCount, bold: true) {
                    onChoose(month)
                }
            }
            Section("Semanas") {
                ForEach(stats.weeks(in: month)) { week in
                    PeriodRow(title: stats.shortTitle(week.range), count: week.count) {
                        onChoose(week.range)
                    }
                }
            }
        }
        .navigationTitle(stats.title(month))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PeriodLabel: View {
    let title: String
    let count: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count) escuchas")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct PeriodRow: View {
    let title: String
    let count: Int
    var bold = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).fontWeight(bold ? .semibold : .regular)
                Spacer()
                Text("\(count) escuchas")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Número de puesto (oro, plata y bronce para los tres primeros)
struct RankBadge: View {
    let rank: Int

    var body: some View {
        let color: Color = rank == 1 ? .yellow : rank == 2 ? Color(white: 0.7) : rank == 3 ? .orange : .clear
        Text("\(rank)")
            .font(.subheadline.weight(.bold).monospacedDigit())
            .foregroundStyle(rank <= 3 ? Color.black.opacity(0.75) : Color.secondary)
            .frame(width: 28, height: 28)
            .background(Circle().fill(color.opacity(rank <= 3 ? 0.9 : 0)))
    }
}
