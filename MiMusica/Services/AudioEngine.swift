import AVFoundation

/// Motor de sonido basado en AVAudioEngine.
/// Dos "platos" (decks) para el fundido; cada uno: reproductor → conversor → ganancia (igualar volumen) → mezclador → ecualizador.
/// El conversor (un mezclador) adapta cualquier frecuencia (44,1 kHz, 48 kHz, 96 kHz…) a la del iPhone,
/// así que cambiar de canción no obliga a reconfigurar el resto del audio.
/// Para la reproducción sin cortes, la siguiente canción se programa justo detrás de la actual en el mismo plato.
@MainActor
final class AudioEngine {
    struct Track {
        let url: URL
        let gainDB: Float
        let token: String
    }

    /// La canción actual ha terminado y no había otra preparada
    var onFinished: (() -> Void)?
    /// Ha empezado (sin corte) la canción preparada; se pasa su token
    var onGaplessAdvance: ((String) -> Void)?
    /// El sistema ha reiniciado el audio (cambio de salida, etc.)
    var onEngineReset: (() -> Void)?

    /// Volumen del temporizador para dormir (0…1)
    var sleepVolume: Float = 1 { didSet { applyVolumes() } }

    private(set) var isCrossfading = false
    var hasTrack: Bool { decks[activeDeck].file != nil }
    var preloadedToken: String? { decks[activeDeck].preloaded?.token }

    private final class Deck {
        let node = AVAudioPlayerNode()
        let converter = AVAudioMixerNode()
        let gainUnit = AVAudioUnitEQ(numberOfBands: 1)
        var file: AVAudioFile?
        var token: String?
        var generation = 0
        var serial = 0
        var currentSerial = -1
        var segmentStartSample: AVAudioFramePosition = 0
        var segmentOffset: Double = 0
        var segmentFrames: AVAudioFrameCount = 0
        var sampleRate: Double = 44_100
        /// Formato con el que está conectado ahora (frecuencia y canales)
        var format: AVAudioFormat?
        var preloaded: (file: AVAudioFile, token: String, gain: Float, serial: Int, frames: AVAudioFrameCount)?
        var fadeVolume: Float = 1
        var lastTime: Double = 0
    }

    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 10)
    /// Velocidad y tono (después del mezclador: afecta a todo lo que suena)
    private let timePitch = AVAudioUnitTimePitch()
    private var decks: [Deck] = []
    private var activeDeck = 0
    private var fadeTimer: Timer?
    private var configObserver: NSObjectProtocol?
    /// Cuándo cambiamos nosotros las conexiones (para no confundirlo con un cambio de salida de audio)
    private var lastReconnect = Date.distantPast

    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// Formato fijo de todo lo que va después del conversor (el del altavoz del iPhone, en estéreo)
    private let busFormat: AVAudioFormat

    init() {
        let outRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        busFormat = AVAudioFormat(standardFormatWithSampleRate: outRate > 0 ? outRate : 48_000, channels: 2)!
        engine.attach(mixer)
        engine.attach(eq)
        engine.attach(timePitch)
        engine.connect(mixer, to: timePitch, format: busFormat)
        engine.connect(timePitch, to: eq, format: busFormat)
        engine.connect(eq, to: engine.mainMixerNode, format: busFormat)
        for i in 0..<2 {
            let deck = Deck()
            engine.attach(deck.node)
            engine.attach(deck.converter)
            engine.attach(deck.gainUnit)
            deck.gainUnit.bands[0].bypass = true
            engine.connect(deck.node, to: deck.converter, format: nil)
            engine.connect(deck.converter, to: deck.gainUnit, format: busFormat)
            engine.connect(deck.gainUnit, to: mixer, fromBus: 0, toBus: i, format: busFormat)
            decks.append(deck)
        }
        for (i, band) in eq.bands.enumerated() {
            band.filterType = i == 0 ? .lowShelf : (i == eq.bands.count - 1 ? .highShelf : .parametric)
            band.frequency = Self.eqFrequencies[i]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        eq.bypass = true
        engine.prepare()

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Si lo hemos provocado nosotros al cambiar de formato, no hay que reiniciar nada
                if Date().timeIntervalSince(self.lastReconnect) < 1.5 { return }
                self.onEngineReset?()
            }
        }
    }

    // MARK: - Ecualizador

    /// Velocidad (0,5–2×) y tono en semitonos (−12…+12)
    func setSpeed(_ rate: Float, pitch semitones: Float) {
        try? guarded {
            timePitch.rate = rate
            timePitch.pitch = semitones * 100
            timePitch.bypass = rate == 1 && semitones == 0
        }
    }

    func applyEQ(_ settings: EQSettings) {
        for (i, band) in eq.bands.enumerated() where i < settings.gains.count {
            band.gain = settings.gains[i]
        }
        eq.globalGain = settings.preamp
        eq.bypass = !settings.enabled
    }

    // MARK: - Cargar y reproducir

    /// Prepara una canción en el plato activo (sin empezar a sonar)
    func load(_ track: Track, at position: Double) throws {
        finishCrossfade()
        let file = try AVAudioFile(forReading: track.url)
        let index = activeDeck
        let deck = decks[index]
        try guarded {
            for d in decks { stop(d) }
            prepare(deck, index: index, file: file, track: track)
            schedule(deck, index: index, from: position)
        }
    }

    /// Devuelve false si el sistema no ha podido reproducir el archivo
    @discardableResult
    func play() -> Bool {
        let deck = decks[activeDeck]
        guard deck.file != nil else { return false }
        do {
            try guarded {
                if !engine.isRunning {
                    // Tras una pausa o interrupción el motor está parado: se vuelve a programar desde donde iba
                    let time = deck.lastTime
                    stop(deck)
                    schedule(deck, index: activeDeck, from: time)
                    try? engine.start()
                }
                deck.node.play()
                if isCrossfading { decks[1 - activeDeck].node.play() }
            }
            return true
        } catch {
            // Segundo intento con el motor reiniciado (pasaba al cambiar de 44,1 a 48 kHz)
            print("No se pudo reproducir, reintentando: \(error)")
            do {
                try guarded {
                    let time = deck.lastTime
                    stop(deck)
                    engine.stop()
                    lastReconnect = Date()
                    engine.prepare()
                    schedule(deck, index: activeDeck, from: time)
                    try? engine.start()
                    deck.node.play()
                }
                return true
            } catch {
                print("No se pudo reproducir: \(error)")
                return false
            }
        }
    }

    /// Ejecuta código de audio capturando los errores que, si no, cerrarían la app
    private func guarded(_ block: () -> Void) throws {
        try ExceptionCatcher.catchException(block)
    }

    func pause() {
        finishCrossfade()
        _ = currentTime
        decks[activeDeck].node.pause()
        // Apaga el motor: así el iPhone sabe que no suena nada
        // (si no, la pantalla de bloqueo sigue mostrando el botón de pausa)
        if engine.isRunning { engine.pause() }
    }

    func stopAll() {
        finishCrossfade()
        for deck in decks {
            stop(deck)
            deck.file = nil
            deck.token = nil
            deck.lastTime = 0
        }
        if engine.isRunning { engine.pause() }
    }

    func seek(to seconds: Double) {
        finishCrossfade()
        let deck = decks[activeDeck]
        guard deck.file != nil else { return }
        let wasPlaying = deck.node.isPlaying
        let index = activeDeck
        try? guarded {
            stop(deck)
            schedule(deck, index: index, from: seconds)
            if wasPlaying {
                if !engine.isRunning { try? engine.start() }
                deck.node.play()
            }
        }
    }

    /// Posición en segundos de la canción actual
    var currentTime: Double {
        let deck = decks[activeDeck]
        guard deck.node.isPlaying,
              let nodeTime = deck.node.lastRenderTime,
              let playerTime = deck.node.playerTime(forNodeTime: nodeTime) else { return deck.lastTime }
        let t = deck.segmentOffset + Double(playerTime.sampleTime - deck.segmentStartSample) / deck.sampleRate
        deck.lastTime = max(0, t)
        return deck.lastTime
    }

    // MARK: - Sin cortes

    /// Programa la siguiente canción justo detrás de la actual. Devuelve false si no se puede
    /// (formato distinto): entonces se cambiará de canción de la forma normal.
    @discardableResult
    func preloadNext(_ track: Track) -> Bool {
        let deck = decks[activeDeck]
        guard !isCrossfading, deck.preloaded == nil, let current = deck.file,
              let file = try? AVAudioFile(forReading: track.url),
              file.processingFormat.sampleRate == current.processingFormat.sampleRate,
              file.processingFormat.channelCount == current.processingFormat.channelCount,
              file.length > 0 else { return false }
        deck.serial += 1
        let serial = deck.serial
        let gen = deck.generation
        let frames = AVAudioFrameCount(file.length)
        let index = activeDeck
        do {
            try guarded {
                deck.node.scheduleSegment(file, startingFrame: 0, frameCount: frames, at: nil,
                                          completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.segmentEnded(deckIndex: index, generation: gen, serial: serial) }
                    }
                }
            }
        } catch {
            return false
        }
        deck.preloaded = (file, track.token, track.gainDB, serial, frames)
        return true
    }

    /// Anula la canción preparada (si cambias la cola justo al final)
    func cancelPreload() {
        guard decks[activeDeck].preloaded != nil else { return }
        seek(to: currentTime)
    }

    // MARK: - Fundido


    func crossfade(to track: Track, duration: Double) throws {
        finishCrossfade()
        let file = try AVAudioFile(forReading: track.url)
        let outgoing = decks[activeDeck]
        let inIndex = 1 - activeDeck
        let incoming = decks[inIndex]
        try guarded {
            stop(incoming)
            prepare(incoming, index: inIndex, file: file, track: track)
            schedule(incoming, index: inIndex, from: 0)
        }

        // La que se apaga ya no debe enlazar con otra canción
        outgoing.preloaded = nil
        activeDeck = inIndex
        isCrossfading = true
        incoming.fadeVolume = 0
        outgoing.fadeVolume = 1
        applyVolumes()
        try guarded {
            if !engine.isRunning { try? engine.start() }
            incoming.node.play()
        }

        let start = Date()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isCrossfading else { return }
                let progress = Float(min(1, Date().timeIntervalSince(start) / max(duration, 0.1)))
                incoming.fadeVolume = progress
                outgoing.fadeVolume = 1 - progress
                self.applyVolumes()
                if progress >= 1 { self.finishCrossfade() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    /// Termina el fundido al momento
    func finishCrossfade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        guard isCrossfading else { return }
        isCrossfading = false
        let outgoing = decks[1 - activeDeck]
        stop(outgoing)
        outgoing.file = nil
        outgoing.token = nil
        outgoing.fadeVolume = 1
        decks[activeDeck].fadeVolume = 1
        applyVolumes()
    }

    // MARK: - Interno

    private static func sameFormat(_ a: AVAudioFormat, _ b: AVAudioFormat) -> Bool {
        a.sampleRate == b.sampleRate && a.channelCount == b.channelCount
    }

    private func prepare(_ deck: Deck, index: Int, file: AVAudioFile, track: Track) {
        let format = file.processingFormat
        // Cambiar las conexiones con el motor en marcha fallaba con archivos de otra frecuencia
        // (la canción se saltaba y había que darle varias veces). Solo se reconecta si hace falta,
        // y con el motor parado.
        if deck.format == nil || !Self.sameFormat(deck.format!, format) {
            lastReconnect = Date()
            do {
                // La entrada de un mezclador se puede cambiar con el audio en marcha
                try guarded {
                    engine.connect(deck.node, to: deck.converter, format: format)
                }
            } catch {
                // Plan B: parar el motor, reconectar y volver a arrancar
                let wasRunning = engine.isRunning
                if wasRunning { engine.stop() }
                engine.disconnectNodeOutput(deck.node)
                engine.connect(deck.node, to: deck.converter, format: format)
                engine.prepare()
                if wasRunning { try? engine.start() }
            }
            deck.format = format
        }
        deck.file = file
        deck.token = track.token
        deck.sampleRate = format.sampleRate
        deck.preloaded = nil
        setGain(deck, track.gainDB)
    }

    private func setGain(_ deck: Deck, _ gain: Float) {
        deck.gainUnit.globalGain = max(-24, min(12, gain))
    }

    private func schedule(_ deck: Deck, index: Int, from position: Double) {
        guard let file = deck.file else { return }
        let sampleRate = file.processingFormat.sampleRate
        let startFrame = min(file.length, AVAudioFramePosition(max(0, position) * sampleRate))
        let frames = AVAudioFrameCount(max(0, file.length - startFrame))
        deck.serial += 1
        deck.currentSerial = deck.serial
        deck.segmentStartSample = 0
        deck.segmentOffset = Double(startFrame) / sampleRate
        deck.segmentFrames = frames
        deck.lastTime = deck.segmentOffset
        let serial = deck.serial
        let gen = deck.generation
        guard frames > 0 else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.segmentEnded(deckIndex: index, generation: gen, serial: serial) }
            }
            return
        }
        deck.node.scheduleSegment(file, startingFrame: startFrame, frameCount: frames, at: nil,
                                  completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.segmentEnded(deckIndex: index, generation: gen, serial: serial) }
            }
        }
    }

    private func stop(_ deck: Deck) {
        deck.generation += 1
        deck.preloaded = nil
        deck.node.stop()
    }

    private func applyVolumes() {
        for deck in decks {
            deck.node.volume = deck.fadeVolume * sleepVolume
        }
    }

    private func segmentEnded(deckIndex: Int, generation: Int, serial: Int) {
        let deck = decks[deckIndex]
        // Callbacks viejos (tras parar o buscar) se ignoran
        guard generation == deck.generation, serial == deck.currentSerial else { return }
        // El plato que se está apagando en un fundido no avisa
        guard deckIndex == activeDeck else { return }

        if let next = deck.preloaded {
            // Empieza la siguiente sin corte
            deck.segmentStartSample += AVAudioFramePosition(deck.segmentFrames)
            deck.segmentOffset = 0
            deck.segmentFrames = next.frames
            deck.currentSerial = next.serial
            deck.file = next.file
            deck.token = next.token
            deck.lastTime = 0
            deck.preloaded = nil
            setGain(deck, next.gain)
            onGaplessAdvance?(next.token)
        } else {
            onFinished?()
        }
    }
}

/// Ajustes del ecualizador
struct EQSettings: Codable, Equatable {
    var enabled = false
    var gains: [Float] = Array(repeating: 0, count: 10)
    var preamp: Float = 0
    var preset = "Plano"

    static let presets: [(name: String, gains: [Float])] = [
        ("Plano", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Graves", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("Agudos", [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        ("Pop", [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]),
        ("Rock", [5, 4, 2, 0, -1, -1, 1, 3, 4, 5]),
        ("Hip-Hop", [6, 5, 2, 3, -1, -1, 1, 0, 2, 3]),
        ("Electrónica", [5, 4, 1, 0, -2, 2, 1, 2, 4, 5]),
        ("Voces", [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
        ("Acústica", [4, 3, 2, 1, 2, 2, 3, 3, 2, 1]),
        ("Jazz", [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
        ("Clásica", [4, 3, 2, 1, 0, 0, 0, 1, 2, 3])
    ]
}
