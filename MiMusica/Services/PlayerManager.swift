import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Reproductor: cola, aleatorio, repetir, fundido entre canciones, registro de escuchas
/// y controles de la pantalla de bloqueo.
/// Usa dos AVPlayer: mientras una canción se apaga, la siguiente arranca en el otro.
@MainActor
@Observable
final class PlayerManager {
    enum RepeatMode { case off, all, one }

    private(set) var queue: [Song] = []
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var isShuffled = false
    private(set) var repeatMode: RepeatMode = .off
    /// Segundos de fundido entre canciones (0 = desactivado)
    private(set) var crossfadeSeconds: Double = UserDefaults.standard.double(forKey: "crossfadeSeconds")

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }

    @ObservationIgnored private var originalQueue: [Song] = []
    @ObservationIgnored private var players: [AVPlayer] = [AVPlayer(), AVPlayer()]
    @ObservationIgnored private var active = 0
    @ObservationIgnored private var timeObservers: [Any] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var statusObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var fadeTimer: Timer?
    @ObservationIgnored private var isCrossfading = false
    // Contador de escucha de la canción actual
    @ObservationIgnored private var listened: Double = 0
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private var countedCurrent = false

    private let stats: StatsStore

    private var activePlayer: AVPlayer { players[active] }
    private var otherPlayer: AVPlayer { players[1 - active] }

    init(stats: StatsStore) {
        self.stats = stats
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        setupObservers()
        setupRemoteCommands()
    }

    // MARK: - Reproducir

    /// Reproduce una lista empezando por una canción (respeta el modo aleatorio actual)
    func play(_ songs: [Song], startAt start: Int) {
        guard songs.indices.contains(start) else { return }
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
    }

    /// Botón "Reproducir": en orden desde el principio
    func playInOrder(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        isShuffled = false
        play(songs, startAt: 0)
    }

    /// Botón "Aleatorio"
    func shufflePlay(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        originalQueue = songs
        isShuffled = true
        queue = songs.shuffled()
        index = 0
        loadCurrent(autoplay: true)
    }

    func playNext(_ song: Song) {
        guard current != nil else { play([song], startAt: 0); return }
        queue.insert(song, at: index + 1)
        if let pos = originalQueue.firstIndex(where: { $0.id == current?.id }) {
            originalQueue.insert(song, at: pos + 1)
        } else {
            originalQueue.append(song)
        }
    }

    /// Añade al final de la cola
    func addToQueue(_ song: Song) {
        guard current != nil else { play([song], startAt: 0); return }
        queue.append(song)
        originalQueue.append(song)
    }

    // MARK: - Editar la cola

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
        guard current != nil else { return }
        var items = queue.enumerated().map { (isCurrent: $0.offset == index, song: $0.element) }
        items.move(fromOffsets: source, toOffset: destination)
        queue = items.map { $0.song }
        index = items.firstIndex(where: { $0.isCurrent }) ?? 0
        if !isShuffled { originalQueue = queue }
    }

    /// Quita canciones de la cola; si quitas la que suena, pasa a la siguiente
    func removeFromQueue(at offsets: IndexSet) {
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
        index = min(max(0, index - before), queue.count - 1)
        if removingCurrent { loadCurrent(autoplay: isPlaying) }
    }

    /// Salta a una posición de la cola
    func jump(to position: Int) {
        guard queue.indices.contains(position) else { return }
        index = position
        loadCurrent(autoplay: true)
    }

    /// Vacía la cola y para la música
    func stop() {
        finishCrossfade()
        activePlayer.pause()
        activePlayer.replaceCurrentItem(with: nil)
        queue = []
        originalQueue = []
        index = 0
        isPlaying = false
        currentTime = 0
        duration = 0
        updateNowPlaying()
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard current != nil else { return }
        if activePlayer.currentItem == nil { loadCurrent(autoplay: true); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        activePlayer.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        finishCrossfade()
        activePlayer.pause()
        isPlaying = false
        updateNowPlaying()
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
    }

    func seek(to seconds: Double) {
        finishCrossfade()
        currentTime = seconds
        lastTick = seconds
        activePlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                          toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func toggleShuffle() {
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
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func setCrossfade(_ seconds: Double) {
        crossfadeSeconds = max(0, min(12, seconds.rounded()))
        UserDefaults.standard.set(crossfadeSeconds, forKey: "crossfadeSeconds")
    }

    // MARK: - Carga de canciones

    private func loadCurrent(autoplay: Bool) {
        finishCrossfade()
        guard let song = current else { return }
        resetListenCounter()
        activePlayer.replaceCurrentItem(with: AVPlayerItem(url: song.url))
        activePlayer.volume = 1
        currentTime = 0
        duration = song.duration
        if autoplay {
            resume()
        } else {
            activePlayer.pause()
            isPlaying = false
            updateNowPlaying()
        }
    }

    private func itemDidFinish(_ item: AVPlayerItem?) {
        // Ignora el final de la canción que se está apagando en el fundido
        guard let item, item === activePlayer.currentItem else { return }
        if repeatMode == .one {
            seek(to: 0)
            resetListenCounter()
            activePlayer.play()
        } else {
            next()
        }
    }

    // MARK: - Fundido entre canciones

    private func nextIndexForAutoAdvance() -> Int? {
        if index + 1 < queue.count { return index + 1 }
        return repeatMode == .all && !queue.isEmpty ? 0 : nil
    }

    private func maybeStartCrossfade() {
        let fade = crossfadeSeconds
        guard fade > 0, !isCrossfading, isPlaying, repeatMode != .one,
              duration > fade * 2, currentTime >= duration - fade,
              let nextIndex = nextIndexForAutoAdvance() else { return }
        startCrossfade(to: nextIndex, fade: fade)
    }

    private func startCrossfade(to nextIndex: Int, fade: Double) {
        let outgoing = activePlayer
        active = 1 - active
        index = nextIndex
        guard let song = current else { return }

        isCrossfading = true
        resetListenCounter()
        let incoming = activePlayer
        incoming.replaceCurrentItem(with: AVPlayerItem(url: song.url))
        incoming.volume = 0
        incoming.play()
        currentTime = 0
        duration = song.duration
        updateNowPlaying()

        let start = Date()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let progress = min(1, Date().timeIntervalSince(start) / fade)
                incoming.volume = Float(progress)
                outgoing.volume = Float(1 - progress)
                if progress >= 1 { self.finishCrossfade() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    /// Termina el fundido al momento: para la canción saliente y deja la nueva a todo volumen
    private func finishCrossfade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        guard isCrossfading else { return }
        isCrossfading = false
        otherPlayer.pause()
        otherPlayer.replaceCurrentItem(with: nil)
        otherPlayer.volume = 1
        activePlayer.volume = 1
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

    private func tick(_ seconds: Double, from playerIndex: Int) {
        guard playerIndex == active, seconds.isFinite else { return }
        let delta = seconds - lastTick
        if isPlaying, delta > 0, delta < 1.5 {
            listened += delta
            checkListened()
        }
        lastTick = seconds
        currentTime = seconds
        if duration <= 0, let d = activePlayer.currentItem?.duration.seconds, d.isFinite, d > 0 {
            duration = d
            updateNowPlaying()
        }
        maybeStartCrossfade()
    }

    // MARK: - Observadores

    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        if type == .began {
            finishCrossfade()
        } else if type == .ended, let optionsRaw,
                  AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
            resume()
        }
    }

    private func setupObservers() {
        for (i, player) in players.enumerated() {
            let observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                                          queue: .main) { [weak self] time in
                let seconds = time.seconds
                MainActor.assumeIsolated { self?.tick(seconds, from: i) }
            }
            timeObservers.append(observer)

            // Mantiene isPlaying correcto si se pausa solo (p. ej. al desconectar los auriculares)
            let status = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, i == self.active else { return }
                    let playing = self.activePlayer.timeControlStatus != .paused
                    if self.isPlaying != playing {
                        self.isPlaying = playing
                        self.updateNowPlaying()
                    }
                }
            }
            statusObservations.append(status)
        }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated { self?.itemDidFinish(item) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw) }
        })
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
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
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
