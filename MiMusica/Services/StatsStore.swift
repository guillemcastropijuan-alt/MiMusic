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
            case .week: return "Semana"
            case .month: return "Mes"
            case .year: return "Año"
            case .all: return "Siempre"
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

    // MARK: - Consultas

    func interval(for period: Period, offset: Int) -> DateInterval? {
        let component: Calendar.Component
        switch period {
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .all: return nil
        }
        guard let reference = calendar.date(byAdding: component, value: -offset, to: Date()) else { return nil }
        return calendar.dateInterval(of: component, for: reference)
    }

    func title(for period: Period, offset: Int) -> String {
        if period == .all { return "Desde siempre" }
        if offset == 0 {
            switch period {
            case .week: return "Esta semana"
            case .month: return "Este mes"
            case .year: return "Este año"
            case .all: break
            }
        }
        guard let interval = interval(for: period, offset: offset) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        switch period {
        case .week:
            formatter.dateFormat = "d MMM yyyy"
            return "Semana del " + formatter.string(from: interval.start)
        case .month:
            formatter.dateFormat = "LLLL yyyy"
            return formatter.string(from: interval.start).capitalized
        default:
            formatter.dateFormat = "yyyy"
            return formatter.string(from: interval.start)
        }
    }

    func summary(period: Period, offset: Int, songs: [Song]) -> Summary {
        let range = interval(for: period, offset: offset)
        let filtered = range.map { r in events.filter { r.contains($0.date) } } ?? events
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        var songCounts: [String: Int] = [:]
        var lastPlayed: [String: Date] = [:]
        var artistCounts: [String: Int] = [:]
        var seconds: Double = 0

        for e in filtered {
            songCounts[e.songID, default: 0] += 1
            lastPlayed[e.songID] = max(lastPlayed[e.songID] ?? .distantPast, e.date)
            seconds += e.seconds
            if let artist = byID[e.songID]?.artist {
                artistCounts[artist, default: 0] += 1
            }
        }

        let topSongs = songCounts
            .compactMap { id, count in byID[id].map { RankedSong(song: $0, count: count) } }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                return (lastPlayed[a.song.id] ?? .distantPast) > (lastPlayed[b.song.id] ?? .distantPast)
            }
        let topArtists = artistCounts
            .map { RankedArtist(name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }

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
