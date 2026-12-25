import Foundation

/// Fotos de artistas (Deezer) y carátulas (iTunes) sacadas de internet.
/// Sus condiciones no permiten guardarlas en una app publicada, así que solo están en tu
/// versión personal (condición PERSONAL de project.yml). En la de la App Store este código
/// no se compila: las imágenes se eligen de Fotos o vienen dentro de los archivos.
enum OnlineImages {
    #if PERSONAL
    static let available = true
    #else
    static let available = false
    #endif
}

/// Letras de internet (LRCLIB).
enum OnlineLyrics {
    /// Interruptor general: si Apple o un titular de derechos se queja, ponlo en false y se
    /// quitan todos los botones de buscar letra. Las letras propias siguen funcionando igual.
    static let search = true

    /// Buscar las de toda la biblioteca de golpe: solo en tu versión personal.
    /// En la de la App Store se buscan canción a canción, al pulsar el botón.
    #if PERSONAL
    static let bulk = search
    #else
    static let bulk = false
    #endif
}
