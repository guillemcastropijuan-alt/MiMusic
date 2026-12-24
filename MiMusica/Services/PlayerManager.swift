import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Una cola guardada (como las colas de Musicolet)
struct QueueRecord: Codable, Identifiable {
    var id = UUID()
    var name: String
    var songIDs: [String] = []
    var originalIDs: [String] = []
    var index = 0
    var position: Double = 0
    var shuffled = false
}

/// Lo que se guarda en disco para recordar dónde te quedaste
private struct SavedPlayerState: Codable {
    var queues: [QueueRecord]
    var activeQueueID: UUID?
    var repeatMode: PlayerManager.RepeatMode
}

/// Reproductor: varias colas, aleatorio, repetir, fundido entre canciones, sin cortes,
/// ecualizador, igualar volumen, temporizador, registro de escuchas y pantalla de bloqueo.
/// El sonido lo hace AudioEngine (AVAudioEngine).
@MainActor
@Observable
final class PlayerManager {
    enum RepeatMode: String, Codable { case off, all, one }

    static let maxQueues = 10

    // Cola que suena ahora
    private(set) var queue: [Song] = []
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isShuffled = false
    private(set) var repeatMode: RepeatMode = .off
    /// Segundos de fundido entre canciones (0 = desactivado)
    private(set) var crossfadeSeconds: Double = UserDefaults.standard.double(forKey: "crossfadeSeconds")

    // Todas las colas
    private(set) var queues: [QueueRecord] = []
    private(set) var activeQueueID: UUID?

    // Temporizador para dormir
    private(set) var sleepEnd: Date?
    private(set) var sleepSongsLeft: Int?
    private(set) var sleepFadeOut: Bool = UserDefaults.standard.object(forKey: "sleepFadeOut") as? Bool ?? true

    // Sonido
    private(set) var gapless: Bool = UserDefaults.standard.object(forKey: "gapless") as? Bool ?? true
    private(set) var normalizeVolume: Bool = UserDefaults.standard.object(forKey: "normalizeVolume") as? Bool ?? true
    private(set) var eqSettings: EQSettings = {
        if let data = UserDefaults.standard.data(forKey: "eqSettings"),
           let s = try? JSONDecoder().decode(EQSettings.self, from: data) { return s }
        return EQSettings()
    }()

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
    var sleepTimerActive: Bool { sleepEnd != nil || sleepSongsLeft != nil }
    var activeQueueNumber: Int? { queues.firstIndex(where: { $0.id == activeQueueID }).map { $0 + 1 } }
    var activeQueueName: String { queues.first(where: { $0.id == activeQueueID })?.name ?? loc("Cola") }

    @ObservationIgnored private var originalQueue: [Song] = []
    private let audio = AudioEngine()
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var preloadedIndex: Int?
    @ObservationIgnored private var songsByID: [String: Song] = [:]
    @ObservationIgnored private var lastSave = Date.distantPast
    // Contador de escucha de la canción actual
    @ObservationIgnored private var listened: Double = 0
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private var countedCurrent = false

    private let stats: StatsStore


    private static var stateURL: URL { Paths.support.appendingPathComponent("colas.json") }

    init(stats: StatsStore) {
        self.stats = stats
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        applyPlus()
        audio.onFinished = { [weak self] in self?.trackDidFinish() }
        audio.onGaplessAdvance = { [weak self] token in self?.gaplessAdvanced(to: token) }
        audio.onEngineReset = { [weak self] in self?.engineWasReset() }
        // Botones del widget
        PlaybackBridge.handler = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle: self.togglePlayPause()
            case .next: self.next()
            case .previous: self.previous()
            }
        }
        setupObservers()
        setupRemoteCommands()
    }

    // MARK: - Recordar dónde te quedaste

    /// Recupera las colas y la canción donde lo dejaste (sin empezar a sonar)
    func restore(songs: [Song]) {
        songsByID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard queue.isEmpty,
              let data = try? Data(contentsOf: Self.stateURL),
              let saved = try? JSONDecoder().decode(SavedPlayerState.self, from: data) else { return }
        queues = saved.queues
        repeatMode = saved.repeatMode
        activeQueueID = saved.activeQueueID ?? queues.first?.id
        // Solo se guardan las 10 más recientes
        while queues.count > Self.maxQueues,
              let oldest = queues.firstIndex(where: { $0.id != activeQueueID }) {
            queues.remove(at: oldest)
        }
        loadActiveRecord(autoplay: false)
    }

    /// Actualiza la lista de canciones conocidas (tras leer la biblioteca)
    func updateLibrary(_ songs: [Song]) {
        songsByID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if queue.isEmpty, activeQueueID != nil { loadActiveRecord(autoplay: false) }
    }

    func saveState() {
        syncActiveRecord()
        let state = SavedPlayerState(queues: queues, activeQueueID: activeQueueID, repeatMode: repeatMode)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: Self.stateURL, options: .atomic)
        }
        lastSave = Date()
    }

    /// Copia el estado de la cola que suena a su registro
    private func syncActiveRecord() {
        guard let id = activeQueueID, let i = queues.firstIndex(where: { $0.id == id }) else { return }
        queues[i].songIDs = queue.map(\.id)
        queues[i].originalIDs = originalQueue.map(\.id)
        queues[i].index = index
        queues[i].position = currentTime
        queues[i].shuffled = isShuffled
    }

    /// Carga en el reproductor la cola activa, en la posición guardada
    private func loadActiveRecord(autoplay: Bool) {
        guard let id = activeQueueID, let record = queues.first(where: { $0.id == id }) else { return }
        let currentID = record.songIDs.indices.contains(record.index) ? record.songIDs[record.index] : nil
        queue = record.songIDs.compactMap { songsByID[$0] }
        originalQueue = record.originalIDs.compactMap { songsByID[$0] }
        if originalQueue.isEmpty { originalQueue = queue }
        isShuffled = record.shuffled
        guard !queue.isEmpty else {
            index = 0
            audio.stopAll()
            isPlaying = false
            currentTime = 0
            duration = 0
            updateNowPlaying()
            return
        }
        index = queue.firstIndex(where: { $0.id == currentID }) ?? min(record.index, queue.count - 1)
        let position = queue[index].id == currentID ? record.position : 0
        loadCurrent(autoplay: autoplay, at: position)
    }

    // MARK: - Colas

    /// Crea una cola nueva (si ya hay 10, se borra la más antigua que no esté sonando)
    private func createQueue(named name: String) {
        syncActiveRecord()
        if queues.count >= Self.maxQueues,
           let oldest = queues.firstIndex(where: { $0.id != activeQueueID }) {
            queues.remove(at: oldest)
        }
        let record = QueueRecord(name: name)
        queues.append(record)
        activeQueueID = record.id
    }

    private func renameActiveQueue(_ name: String) {
        guard let id = activeQueueID, let i = queues.firstIndex(where: { $0.id == id }) else { return }
        queues[i].name = name
    }

    func switchToQueue(_ id: UUID) {
        guard id != activeQueueID, queues.contains(where: { $0.id == id }) else { return }
        let wasPlaying = isPlaying
        syncActiveRecord()
        activeQueueID = id
        loadActiveRecord(autoplay: wasPlaying)
        saveState()
    }

    func closeQueue(_ id: UUID) {
        guard let i = queues.firstIndex(where: { $0.id == id }) else { return }
        let wasActive = id == activeQueueID
        queues.remove(at: i)
        if wasActive {
            activeQueueID = queues.isEmpty ? nil : queues[min(i, queues.count - 1)].id
            if activeQueueID == nil {
                clearPlayback()
            } else {
                loadActiveRecord(autoplay: false)
            }
        }
        saveState()
    }

    func renameQueue(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let i = queues.firstIndex(where: { $0.id == id }) else { return }
        queues[i].name = trimmed
        saveState()
    }

    // MARK: - Reproducir

    /// Reproduce una lista en la cola actual (que pasa a llamarse como la lista)
    func play(_ songs: [Song], startAt start: Int, from name: String = loc("Cola")) {
        guard songs.indices.contains(start) else { return }
        if activeQueueID == nil { createQueue(named: name) } else { renameActiveQueue(name) }
        fill(songs, startAt: start)
    }

    /// Reproduce una lista en una cola nueva, sin tocar las demás
    func playInNewQueue(_ songs: [Song], startAt start: Int = 0, from name: String, shuffle: Bool = false) {
        guard songs.indices.contains(start) else { return }
        createQueue(named: name)
        if shuffle {
            originalQueue = songs
            isShuffled = true
            queue = songs.shuffled()
            index = 0
            loadCurrent(autoplay: true)
            saveState()
        } else {
            fill(songs, startAt: start)
        }
    }

    private func fill(_ songs: [Song], startAt start: Int) {
        originalQueue = songs
        if isShuffled {
            var rest = songs
            let first = rest.remove(at: start)
            queue = [first] + rest.shuffled()
            index = 0
        } else {
            queue = songs
            index = start
        }
        loadCurrent(autoplay: true)
        saveState()
    }

    /// Botón "Reproducir": en orden desde el principio
    func playInOrder(_ songs: [Song], from name: String = loc("Cola")) {
        guard !songs.isEmpty else { return }
        isShuffled = false
        play(songs, startAt: 0, from: name)
    }

    /// Botón "Aleatorio"
    func shufflePlay(_ songs: [Song], from name: String = loc("Cola")) {
        guard !songs.isEmpty else { return }
        if activeQueueID == nil { createQueue(named: name) } else { renameActiveQueue(name) }
        originalQueue = songs
        isShuffled = true
        queue = songs.shuffled()
        index = 0
        loadCurrent(autoplay: true)
        saveState()
    }

    func playNext(_ song: Song) {
        dropPreload()
        guard current != nil else { play([song], startAt: 0, from: song.title); return }
        queue.insert(song, at: index + 1)
        if let pos = originalQueue.firstIndex(where: { $0.id == current?.id }) {
            originalQueue.insert(song, at: pos + 1)
        } else {
            originalQueue.append(song)
        }
        saveState()
    }

    /// Añade al final de la cola
    func addToQueue(_ song: Song) {
        guard current != nil else { play([song], startAt: 0, from: song.title); return }
        queue.append(song)
        originalQueue.append(song)
        saveState()
    }

    // MARK: - Editar la cola

    /// Si la siguiente canción ya estaba enlazada (últimos segundos), se deshace
    private func dropPreload() {
        if let n = preloadedIndex, n >= 0 { audio.cancelPreload() }
        preloadedIndex = nil
    }

    /// Canciones que vienen después de la actual
    var upcoming: [Song] {
        index + 1 < queue.count ? Array(queue[(index + 1)...]) : []
    }

    /// Tiempo que falta para acabar la cola
    var remainingTime: Double {
        guard index < queue.count else { return 0 }
        let rest = queue[index...].reduce(0) { $0 + $1.duration }
        return max(0, rest - currentTime)
    }

    /// Mueve canciones dentro de la cola completa (la que suena sigue sonando)
    func moveInQueue(from source: IndexSet, to destination: Int) {
        dropPreload()
        guard current != nil else { return }
        var items = queue.enumerated().map { (isCurrent: $0.offset == index, song: $0.element) }
        items.move(fromOffsets: source, toOffset: destination)
        queue = items.map { $0.song }
        index = items.firstIndex(where: { $0.isCurrent }) ?? 0
        if !isShuffled { originalQueue = queue }
        saveState()
    }

    /// Quita canciones de la cola; si quitas la que suena, pasa a la siguiente
    func removeFromQueue(at offsets: IndexSet) {
        dropPreload()
        guard !queue.isEmpty else { return }
        let removingCurrent = offsets.contains(index)
        let removed = offsets.map { queue[$0] }
        let before = offsets.filter { $0 < index }.count
        queue.remove(atOffsets: offsets)
        for song in removed {
            if let pos = originalQueue.firstIndex(where: { $0.id == song.id }) {
                originalQueue.remove(at: pos)
            }
        }
        guard !queue.isEmpty else { stop(); return }
        // Si quitas la que suena y era la última, no vuelve a sonar la anterior: se queda en pausa
        let wasLast = removingCurrent && index - before >= queue.count
        index = min(max(0, index - before), queue.count - 1)
        if removingCurrent { loadCurrent(autoplay: isPlaying && !wasLast) }
        saveState()
    }

    /// Salta a una posición de la cola
    func jump(to position: Int) {
        guard queue.indices.contains(position) else { return }
        index = position
        loadCurrent(autoplay: true)
        saveState()
    }

    /// Cierra la cola que suena (pasa a otra si hay)
    func stop() {
        if let id = activeQueueID {
            closeQueue(id)
        } else {
            clearPlayback()
        }
    }

    private func clearPlayback() {
        audio.stopAll()
        preloadedIndex = nil
        queue = []
        originalQueue = []
        index = 0
        isPlaying = false
        currentTime = 0
        duration = 0
        updateNowPlaying()
    }

    // MARK: - Controles

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard current != nil else { return }
        if !audio.hasTrack { loadCurrent(autoplay: true, at: currentTime); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard audio.play() else {
            // Este archivo da problemas: se salta a la siguiente en vez de cerrarse la app
            isPlaying = false
            if index + 1 < queue.count {
                index += 1
                loadCurrent(autoplay: true)
            }
            return
        }
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        audio.pause()
        isPlaying = false
        updateNowPlaying()
        saveState()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
            loadCurrent(autoplay: true)
        } else if repeatMode == .all {
            index = 0
            loadCurrent(autoplay: true)
        } else {
            // Fin de la cola: vuelve a la primera y se para
            index = 0
            loadCurrent(autoplay: false)
        }
        saveState()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
        } else if index > 0 {
            index -= 1
            loadCurrent(autoplay: true)
        } else if repeatMode == .all {
            index = queue.count - 1
            loadCurrent(autoplay: true)
        } else {
            seek(to: 0)
        }
        saveState()
    }

    func seek(to seconds: Double) {
        preloadedIndex = nil
        currentTime = seconds
        lastTick = seconds
        audio.seek(to: seconds)
        updateNowPlaying()
    }

    func toggleShuffle() {
        dropPreload()
        isShuffled.toggle()
        guard let song = current else { return }
        if isShuffled {
            var rest = originalQueue
            if let pos = rest.firstIndex(where: { $0.id == song.id }) { rest.remove(at: pos) }
            queue = [song] + rest.shuffled()
            index = 0
        } else {
            queue = originalQueue
            index = originalQueue.firstIndex(where: { $0.id == song.id }) ?? 0
        }
        saveState()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        saveState()
    }

    func setCrossfade(_ seconds: Double) {
        crossfadeSeconds = max(0, min(12, seconds.rounded()))
        UserDefaults.standard.set(crossfadeSeconds, forKey: "crossfadeSeconds")
    }

    // MARK: - Temporizador para dormir

    func setSleepTimer(minutes: Int) {
        sleepEnd = Date().addingTimeInterval(Double(minutes) * 60)
        sleepSongsLeft = nil
    }

    /// 1 = al acabar la canción actual
    func setSleepAfterSongs(_ count: Int) {
        sleepSongsLeft = max(1, count)
        sleepEnd = nil
    }

    func cancelSleepTimer() {
        sleepEnd = nil
        sleepSongsLeft = nil
        audio.sleepVolume = 1
    }

    func setSleepFadeOut(_ value: Bool) {
        sleepFadeOut = value
        UserDefaults.standard.set(value, forKey: "sleepFadeOut")
    }

    /// Se llama varias veces por segundo mientras suena
    private func checkSleepTimer() {
        let fadeLength = 15.0
        if let end = sleepEnd {
            let remaining = end.timeIntervalSinceNow
            if remaining <= 0 {
                sleepEnd = nil
                pause()
                audio.sleepVolume = 1
                return
            }
            if sleepFadeOut, remaining < fadeLength {
                audio.sleepVolume = Float(max(0, remaining / fadeLength))
            }
        } else if sleepSongsLeft == 1, sleepFadeOut, duration > fadeLength * 2 {
            let remaining = duration - currentTime
            if remaining < fadeLength {
                audio.sleepVolume = Float(max(0, remaining / fadeLength))
            }
        }
    }

    /// Cuenta una canción terminada. Devuelve true si hay que pararse aquí.
    private func sleepAfterSongFinished() -> Bool {
        guard let left = sleepSongsLeft else { return false }
        if left <= 1 {
            sleepSongsLeft = nil
            return true
        }
        sleepSongsLeft = left - 1
        return false
    }

    // MARK: - Carga de canciones

    private func track(for song: Song) -> AudioEngine.Track {
        let gain = normalizeNow ? (LoudnessStore.shared.gain(for: song.id) ?? 0) : 0
        return AudioEngine.Track(url: song.url, gainDB: gain, token: song.id)
    }

    private func loadCurrent(autoplay: Bool, at position: Double = 0) {
        preloadedIndex = nil
        guard let song = current else { return }
        resetListenCounter()
        audio.sleepVolume = sleepEnd == nil && sleepSongsLeft == nil ? 1 : audio.sleepVolume
        currentTime = position
        lastTick = position
        duration = song.duration
        do {
            try audio.load(track(for: song), at: position)
        } catch {
            // Archivo que ya no existe o no se puede leer: salta a la siguiente
            print("No se puede abrir \(song.id): \(error)")
            isPlaying = false
            updateNowPlaying()
            if autoplay, index + 1 < queue.count {
                index += 1
                loadCurrent(autoplay: true)
            }
            return
        }
        if autoplay {
            resume()
        } else {
            audio.pause()
            isPlaying = false
            updateNowPlaying()
        }
        prepareLoudness()
    }

    /// La canción actual ha terminado (sin otra enlazada)
    private func trackDidFinish() {
        if sleepAfterSongFinished() {
            // Temporizador: deja preparada la siguiente, pero en pausa
            if index + 1 < queue.count { index += 1 } else if repeatMode == .all { index = 0 }
            loadCurrent(autoplay: false)
            audio.sleepVolume = 1
            saveState()
            return
        }
        if repeatMode == .one {
            resetListenCounter()
            seek(to: 0)
            audio.play()
        } else {
            next()
        }
    }

    /// Ha empezado sin corte la canción que estaba preparada
    private func gaplessAdvanced(to token: String) {
        _ = sleepAfterSongFinished()
        if let n = preloadedIndex, queue.indices.contains(n), queue[n].id == token {
            index = n
        } else if let n = queue.indices.first(where: { $0 > index && queue[$0].id == token })
                    ?? queue.firstIndex(where: { $0.id == token }) {
            index = n
        }
        preloadedIndex = nil
        resetListenCounter()
        currentTime = 0
        duration = current?.duration ?? 0
        updateNowPlaying()
        saveState()
        prepareLoudness()
    }

    /// El sistema reinició el audio (p. ej. al cambiar de auriculares): vuelve a donde iba
    private func engineWasReset() {
        guard current != nil else { return }
        let wasPlaying = isPlaying
        loadCurrent(autoplay: wasPlaying, at: currentTime)
    }

    // MARK: - Sin cortes, ecualizador y volumen

    func setGapless(_ value: Bool) {
        gapless = value
        UserDefaults.standard.set(value, forKey: "gapless")
        if !value { audio.cancelPreload(); preloadedIndex = nil }
    }

    func setNormalizeVolume(_ value: Bool) {
        normalizeVolume = value
        UserDefaults.standard.set(value, forKey: "normalizeVolume")
        if value { prepareLoudness() }
    }

    // MARK: - Plus: lo que has elegido se guarda siempre, pero solo suena si tienes Plus

    var fadeNow: Double { PlusStore.shared.isPlus ? crossfadeSeconds : 0 }
    var normalizeNow: Bool { PlusStore.shared.isPlus && normalizeVolume }

    func applyPlus() {
        let on = PlusStore.shared.isPlus
        var eq = eqSettings
        if !on { eq.enabled = false }
        audio.applyEQ(eq)
        audio.setSpeed(on ? playbackRate : 1, pitch: on ? pitchSemitones : 0)
    }

    // MARK: - Velocidad y tono

    private(set) var playbackRate: Float = UserDefaults.standard.object(forKey: "playbackRate") as? Float ?? 1
    private(set) var pitchSemitones: Float = UserDefaults.standard.object(forKey: "pitchSemitones") as? Float ?? 0

    func setSpeed(rate: Float? = nil, pitch: Float? = nil) {
        if let rate { playbackRate = min(max(rate, 0.5), 2) }
        if let pitch { pitchSemitones = min(max(pitch, -12), 12) }
        applyPlus()
        UserDefaults.standard.set(playbackRate, forKey: "playbackRate")
        UserDefaults.standard.set(pitchSemitones, forKey: "pitchSemitones")
        updateNowPlaying()
    }

    func setEQ(_ settings: EQSettings) {
        eqSettings = settings
        applyPlus()
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: "eqSettings")
        }
    }

    /// Mide el volumen de la canción actual y de las dos siguientes (si no lo estaba)
    private func prepareLoudness() {
        guard normalizeNow, !queue.isEmpty else { return }
        let songs = (0..<3).compactMap { offset -> Song? in
            let i = index + offset
            return queue.indices.contains(i) ? queue[i] : nil
        }
        Task {
            for song in songs {
                await LoudnessStore.shared.analyze(songID: song.id, url: song.url)
            }
        }
    }

    /// Prepara la siguiente canción en los últimos segundos para que entre sin corte
    private func maybePreloadNext() {
        guard gapless, preloadedIndex == nil, fadeNow == 0, repeatMode != .one,
              sleepSongsLeft != 1, duration > 0, duration - currentTime < 10,
              let n = nextIndexForAutoAdvance() else { return }
        if audio.preloadNext(track(for: queue[n])) {
            preloadedIndex = n
        } else {
            preloadedIndex = -1 // no se puede: se cambiará de la forma normal
        }
    }

    // MARK: - Fundido entre canciones

    private func nextIndexForAutoAdvance() -> Int? {
        if index + 1 < queue.count { return index + 1 }
        return repeatMode == .all && !queue.isEmpty ? 0 : nil
    }

    private func maybeStartCrossfade() {
        let fade = fadeNow
        guard fade > 0, !audio.isCrossfading, isPlaying, repeatMode != .one, sleepSongsLeft != 1,
              duration > fade * 2, currentTime >= duration - fade,
              let nextIndex = nextIndexForAutoAdvance() else { return }
        startCrossfade(to: nextIndex, fade: fade)
    }

    private func startCrossfade(to nextIndex: Int, fade: Double) {
        _ = sleepAfterSongFinished()
        index = nextIndex
        guard let song = current else { return }
        resetListenCounter()
        preloadedIndex = nil
        do {
            try audio.crossfade(to: track(for: song), duration: fade)
        } catch {
            loadCurrent(autoplay: true)
            return
        }
        currentTime = 0
        lastTick = 0
        duration = song.duration
        updateNowPlaying()
        saveState()
        prepareLoudness()
    }

    // MARK: - Registro de escuchas

    private func resetListenCounter() {
        listened = 0
        lastTick = 0
        countedCurrent = false
    }

    /// Cuenta como escuchada al oír la mitad de la canción (máximo 4 minutos)
    private func checkListened() {
        guard !countedCurrent, let song = current else { return }
        let threshold = duration > 0 ? min(duration * 0.5, 240) : 30
        if listened >= threshold {
            countedCurrent = true
            stats.record(song, seconds: duration > 0 ? duration : listened)
        }
    }

    /// Se llama 4 veces por segundo
    private func tick() {
        guard isPlaying else { return }
        var seconds = audio.currentTime
        if duration > 0 { seconds = min(seconds, duration) }
        let delta = seconds - lastTick
        if delta > 0, delta < 1.5 {
            listened += delta
            checkListened()
        }
        lastTick = seconds
        currentTime = seconds
        checkSleepTimer()
        // Guarda la posición de vez en cuando por si se cierra la app
        if Date().timeIntervalSince(lastSave) > 15 { saveState() }
        maybeStartCrossfade()
        maybePreloadNext()
    }

    // MARK: - Observadores

    private func setupObservers() {
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw) }
        })
        // Al desconectar los auriculares, pausa (como hace el iPhone)
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if let reasonRaw, AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable {
                    self?.pause()
                }
            }
        })
    }

    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        if type == .began {
            audio.pause()
            isPlaying = false
            updateNowPlaying()
            saveState()
        } else if type == .ended, let optionsRaw,
                  AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
            loadCurrent(autoplay: true, at: currentTime)
        }
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = e.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    /// Información de la pantalla de bloqueo y el Centro de control
    private func updateNowPlaying() {
        WidgetPublisher.publish(song: current, isPlaying: isPlaying)
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(PlusStore.shared.isPlus ? playbackRate : 1) : 0.0
        ]
        if let image = ArtworkCache.shared.image(for: song) {
            info[MPMediaItemPropertyArtwork] = Self.makeArtwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
