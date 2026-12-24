import Foundation
import Observation

/// Historial de escuchas: cada vez que una canción cuenta como escuchada se guarda una línea
@MainActor
@Observable
final class StatsStore {
    enum Period: String, CaseIterable, Identifiable {
        case week, month, year, all
        var id: String { rawValue }
        var label: String {
            switch self {
            case .week: return loc("Semana")
            case .month: return loc("Mes")
            case .year: return loc("Año")
            case .all: return loc("Siempre")
            }
        }
    }

    struct RankedSong: Identifiable {
        let song: Song
        let count: Int
        var id: String { song.id }
    }

    struct RankedArtist: Identifiable {
        let name: String
        let count: Int
        var minutes: Int = 0
        var songs: Int = 0
        var id: String { name }
    }

    struct Summary {
        let plays: Int
        let minutes: Int
        let uniqueSongs: Int
        let topSongs: [RankedSong]
        let topArtists: [RankedArtist]
    }

    private(set) var events: [PlayEvent] = []

    @ObservationIgnored private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // la semana empieza el lunes
        cal.locale = Locale(identifier: "es_ES")
        return cal
    }()

    init() {
        events = Self.loadLog()
    }

    // MARK: - Registrar

    func record(_ song: Song, seconds: Double) {
        let event = PlayEvent(date: Date(), songID: song.id, seconds: seconds)
        events.append(event)
        Self.append(event)
    }

    // MARK: - Periodos

    /// Un periodo concreto: una semana, un mes, un año o desde siempre
    struct StatsRange: Equatable {
        let kind: Period
        let start: Date
    }

    struct PeriodCount: Identifiable {
        let range: StatsRange
        let count: Int
        var id: Date { range.start }
    }

    private func component(for kind: Period) -> Calendar.Component? {
        switch kind {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        case .all: return nil
        }
    }

    /// El periodo de ese tipo que contiene la fecha (por defecto, hoy)
    func range(kind: Period, containing date: Date = Date()) -> StatsRange {
        guard let comp = component(for: kind),
              let interval = calendar.dateInterval(of: comp, for: date) else {
            return StatsRange(kind: .all, start: .distantPast)
        }
        return StatsRange(kind: kind, start: interval.start)
    }

    func interval(_ r: StatsRange) -> DateInterval? {
        guard let comp = component(for: r.kind) else { return nil }
        return calendar.dateInterval(of: comp, for: r.start)
    }

    /// Periodo anterior (-1) o siguiente (+1)
    func shifted(_ r: StatsRange, by n: Int) -> StatsRange {
        guard let comp = component(for: r.kind),
              let date = calendar.date(byAdding: comp, value: n, to: r.start) else { return r }
        return range(kind: r.kind, containing: date)
    }

    func isCurrentOrFuture(_ r: StatsRange) -> Bool {
        guard let i = interval(r) else { return true }
        return i.end > Date()
    }

    /// Sin Plus se ve el periodo de ahora y unos días más al acabar (2 la semana,
    /// 7 el mes y todo enero el año). Las escuchas se guardan siempre.
    func isLocked(_ r: StatsRange) -> Bool {
        guard !PlusStore.shared.isPlus, let end = interval(r)?.end else { return false }
        let until: Date?
        switch r.kind {
        case .week: until = calendar.date(byAdding: .day, value: 2, to: end)
        case .month: until = calendar.date(byAdding: .day, value: 7, to: end)
        case .year: until = calendar.date(byAdding: .month, value: 1, to: end)
        case .all: until = nil
        }
        return until.map { Date() >= $0 } ?? false
    }

    func title(_ r: StatsRange) -> String {
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = appLocale
        switch r.kind {
        case .all:
            return loc("Desde siempre")
        case .week:
            // "Semana del 1 ene – 7 ene 2026": que se vea qué días son
            let end = Calendar.current.date(byAdding: .day, value: 6, to: r.start) ?? r.start
            let sameYear = Calendar.current.component(.year, from: r.start) == Calendar.current.component(.year, from: end)
            formatter.setLocalizedDateFormatFromTemplate(sameYear ? "dMMM" : "dMMMyyyy")
            let from = formatter.string(from: r.start)
            formatter.setLocalizedDateFormatFromTemplate("dMMMyyyy")
            let days = "\(from) – \(formatter.string(from: end))"
            if r == range(kind: .week, containing: now) { return loc("Esta semana") + " · " + days }
            return loc("Semana del %@", days)
        case .month:
            formatter.dateFormat = "LLLL yyyy"
            return formatter.string(from: r.start).capitalized
        case .year:
            formatter.dateFormat = "yyyy"
            return formatter.string(from: r.start)
        }
    }

    /// Nombre corto para el selector ("Diciembre", "1 – 7 dic")
    func shortTitle(_ r: StatsRange) -> String {
        let formatter = DateFormatter()
        formatter.locale = appLocale
        switch r.kind {
        case .month:
            formatter.dateFormat = "LLLL"
            return formatter.string(from: r.start).capitalized
        case .week:
            guard let i = interval(r),
                  let last = calendar.date(byAdding: .day, value: -1, to: i.end) else { return title(r) }
            formatter.dateFormat = "d MMM"
            return formatter.string(from: r.start) + " – " + formatter.string(from: last)
        default:
            return title(r)
        }
    }

    // MARK: - Selector año → meses → semanas

    func years() -> [PeriodCount] {
        var counts: [Int: Int] = [:]
        for e in events { counts[calendar.component(.year, from: e.date), default: 0] += 1 }
        let thisYear = calendar.component(.year, from: Date())
        if counts[thisYear] == nil { counts[thisYear] = 0 }
        return counts.keys.sorted(by: >).compactMap { year in
            guard let date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else { return nil }
            return PeriodCount(range: range(kind: .year, containing: date), count: counts[year] ?? 0)
        }
    }

    func months(in year: StatsRange) -> [PeriodCount] {
        guard let yearInterval = interval(year) else { return [] }
        var result: [PeriodCount] = []
        var date = yearInterval.start
        while date < yearInterval.end && date <= Date() {
            let r = range(kind: .month, containing: date)
            result.append(PeriodCount(range: r, count: count(in: r)))
            guard let next = calendar.date(byAdding: .month, value: 1, to: date) else { break }
            date = next
        }
        return result.reversed()
    }

    /// Semanas (de lunes a domingo) que tocan ese mes
    func weeks(in month: StatsRange) -> [PeriodCount] {
        guard let monthInterval = interval(month) else { return [] }
        var result: [PeriodCount] = []
        var r = range(kind: .week, containing: monthInterval.start)
        while r.start < monthInterval.end && r.start <= Date() {
            result.append(PeriodCount(range: r, count: count(in: r)))
            r = shifted(r, by: 1)
        }
        return result.reversed()
    }

    private func count(in r: StatsRange) -> Int {
        guard let i = interval(r) else { return events.count }
        return events.reduce(0) { $0 + (i.contains($1.date) ? 1 : 0) }
    }

    // MARK: - Resumen

    func summary(range r: StatsRange, songs: [Song],
                 splitArtists: (String) -> [String] = { [$0] }) -> Summary {
        let span = interval(r)
        let filtered = span.map { i in events.filter { i.contains($0.date) } } ?? events
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        var songCounts: [String: Int] = [:]
        var lastPlayed: [String: Date] = [:]
        var artistCounts: [String: Int] = [:]
        var artistSeconds: [String: Double] = [:]
        var artistSongs: [String: Set<String>] = [:]
        var seconds: Double = 0

        for e in filtered {
            songCounts[e.songID, default: 0] += 1
            lastPlayed[e.songID] = max(lastPlayed[e.songID] ?? .distantPast, e.date)
            seconds += e.seconds
            // Cada artista de una colaboración suma por separado
            if let raw = byID[e.songID]?.artist {
                for artist in Set(splitArtists(raw)) {
                    artistCounts[artist, default: 0] += 1
                    artistSeconds[artist, default: 0] += e.seconds
                    artistSongs[artist, default: []].insert(e.songID)
                }
            }
        }

        let topSongs = songCounts
            .compactMap { id, count in byID[id].map { RankedSong(song: $0, count: count) } }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                return (lastPlayed[a.song.id] ?? .distantPast) > (lastPlayed[b.song.id] ?? .distantPast)
            }
        let topArtists = artistCounts
            .map { RankedArtist(name: $0.key, count: $0.value,
                                minutes: Int((artistSeconds[$0.key] ?? 0) / 60),
                                songs: artistSongs[$0.key]?.count ?? 0) }
            .sorted { $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.count > $1.count }

        return Summary(plays: filtered.count,
                       minutes: Int(seconds / 60),
                       uniqueSongs: songCounts.count,
                       topSongs: Array(topSongs.prefix(100)),
                       topArtists: Array(topArtists.prefix(10)))
    }

    /// Últimas canciones escuchadas (sin repetir), la más reciente primero
    func recentlyPlayedIDs(limit: Int = 100) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for e in events.reversed() where !seen.contains(e.songID) {
            seen.insert(e.songID)
            result.append(e.songID)
            if result.count >= limit { break }
        }
        return result
    }

    /// Escuchas por canción (desde siempre)
    func playCounts() -> [String: Int] {
        var counts: [String: Int] = [:]
        for e in events { counts[e.songID, default: 0] += 1 }
        return counts
    }

    /// Última vez que se escuchó cada canción
    func lastPlayedDates() -> [String: Date] {
        var dates: [String: Date] = [:]
        for e in events { dates[e.songID] = e.date }
        return dates
    }

    func playedIDs() -> Set<String> {
        Set(events.map(\.songID))
    }

    func playCount(for songID: String) -> Int {
        events.reduce(0) { $0 + ($1.songID == songID ? 1 : 0) }
    }

    // MARK: - Guardado (una línea por escucha: fecha \t segundos \t canción)

    private static var logURL: URL { Paths.support.appendingPathComponent("escuchas.log") }

    private static func loadLog() -> [PlayEvent] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        var result: [PlayEvent] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3,
                  let ts = Double(parts[0]),
                  let secs = Double(parts[1]) else { continue }
            result.append(PlayEvent(date: Date(timeIntervalSince1970: ts),
                                    songID: String(parts[2]),
                                    seconds: secs))
        }
        return result
    }

    private static func append(_ event: PlayEvent) {
        let line = "\(Int(event.date.timeIntervalSince1970))\t\(Int(event.seconds))\t\(event.songID)\n"
        let data = Data(line.utf8)
        let url = logURL
        if FileManager.default.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }
}
