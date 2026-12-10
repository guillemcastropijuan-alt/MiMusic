import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Reproductor: cola, aleatorio, repetir, segundo plano y controles de la pantalla de bloqueo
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

    var current: Song? { queue.indices.contains(index) ? queue[index] : nil }

    @ObservationIgnored private var originalQueue: [Song] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    private let player = AVPlayer()

    init() {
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

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard current != nil else { return }
        if player.currentItem == nil { loadCurrent(autoplay: true); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        player.pause()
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
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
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

    // MARK: - Internos

    private func loadCurrent(autoplay: Bool) {
        guard let song = current else { return }
        player.replaceCurrentItem(with: AVPlayerItem(url: song.url))
        currentTime = 0
        duration = song.duration
        if autoplay {
            resume()
        } else {
            player.pause()
            isPlaying = false
            updateNowPlaying()
        }
    }

    private func itemDidFinish() {
        if repeatMode == .one {
            seek(to: 0)
            player.play()
        } else {
            next()
        }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = seconds
        if duration <= 0, let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 {
            duration = d
            updateNowPlaying()
        }
    }

    private func handleInterruption(typeRaw: UInt?, optionsRaw: UInt?) {
        guard let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        if type == .ended, let optionsRaw,
           AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
            resume()
        }
    }

    private func setupObservers() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemDidFinish() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(typeRaw: typeRaw, optionsRaw: optionsRaw) }
        })

        // Mantiene isPlaying correcto si se pausa solo (p. ej. al desconectar los auriculares)
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in
                guard let self, self.isPlaying != playing else { return }
                self.isPlaying = playing
                self.updateNowPlaying()
            }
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
