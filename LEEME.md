# Mi Música: reproductor de música descargada para iPhone

App nativa en SwiftUI (iOS 17 o superior). Puedes compilarla e instalarla **sin Mac**.

## Qué hace
- Lee los mp3, m4a, aac, wav, aiff y flac que hay en la carpeta de la app
- Importa canciones desde la app Archivos (botón **+**)
- Recoge las canciones que pasas desde el ordenador por cable
- Tiene pestañas de Canciones, Álbumes y Playlists, con buscador
- Muestra la carátula, el título, el artista, el álbum y el número de pista (lo saca de las etiquetas del archivo)
- Tiene aleatorio, repetir (todo / una) y «Reproducir a continuación»
- Sigue sonando con el móvil bloqueado, con controles en la pantalla de bloqueo y el Centro de control, y tiene botón de AirPlay/Bluetooth

---

## Paso 1: Compilar la app en GitHub (gratis, en un Mac en la nube)
1. Créate una cuenta en github.com si no tienes.
2. Instala **GitHub Desktop**, crea un repositorio nuevo (por ejemplo `MiMusica`) y copia dentro **todo el contenido** de esta carpeta. La carpeta oculta `.github` tiene que ir también.
3. Pulsa *Commit to main* y luego *Publish repository*. El repositorio puede ser privado.
4. En github.com, abre tu repositorio, ve a la pestaña **Actions** y verás «Compilar IPA» en marcha (tarda unos 5 minutos).
5. Cuando salga el ✅, entra en la ejecución y, abajo del todo, en **Artifacts**, descarga `MiMusica-ipa`. Descomprímelo y tendrás `MiMusica.ipa`.

Si sale una ❌, abre el paso que ha fallado, copia el error y pásamelo.

## Paso 2: Instalarla en el iPhone con Sideloadly (Windows o Mac)
1. En Windows, instala **iTunes desde la web de Apple** (la versión de la Microsoft Store no sirve).
2. Descarga Sideloadly desde sideloadly.io.
3. Conecta el iPhone por cable y acepta «Confiar en este ordenador».
4. En Sideloadly, arrastra `MiMusica.ipa`, escribe tu Apple ID y pulsa **Start**.
5. En el iPhone:
   - Ve a Ajustes › Privacidad y seguridad › **Modo de desarrollador**, actívalo y reinicia.
   - Ve a Ajustes › General › **VPN y gestión de dispositivos**, toca tu Apple ID y pulsa **Confiar**.

⚠️ Si usas un Apple ID gratuito, la app **caduca a los 7 días**. Para que vuelva a funcionar, reinstálala con Sideloadly usando el mismo .ipa. **No la borres**: si reinstalas encima, conservas las canciones y las playlists. Con la cuenta de desarrollador de pago (99 €/año) dura un año.

## Paso 3: Meter música
- **Desde Archivos:** en la pestaña Canciones, pulsa **+** y elige las canciones (puedes coger varias a la vez).
- **Desde el ordenador:** conecta el iPhone y, según tu sistema:
  - En Windows, abre la app *Dispositivos Apple* (o iTunes) › **Archivos** › Mi Música y arrastra las canciones.
  - En Mac, abre Finder › tu iPhone › **Archivos** › Mi Música y arrastra las canciones.
- **Desde Archivos, a mano:** en Archivos › En mi iPhone › **Mi Música** puedes copiar o mover canciones (también dentro de subcarpetas).

La app detecta las canciones nuevas al abrirla. También puedes deslizar hacia abajo en la lista para buscarlas.

## Estructura
```
project.yml                 → definición del proyecto (XcodeGen genera el .xcodeproj)
.github/workflows/build.yml → compila el .ipa en GitHub Actions
MiMusica/
  MiMusicaApp.swift         → arranque y pestañas
  Models/                   → Song, Playlist, Album
  Services/                 → escaneo de la carpeta, lectura de etiquetas, reproductor
  Views/                    → pantallas (Canciones, Álbumes, Playlists, Reproductor)
```
