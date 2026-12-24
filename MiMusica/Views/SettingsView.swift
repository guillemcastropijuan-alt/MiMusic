import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppSettings.self) private var design
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @State private var showImporter = false
    @State private var language = AppLanguage.current
    @State private var languageChanged = false

    var body: some View {
        Form {
            // Cómo se ve y cómo se usa la app
            Section {
                NavigationLink {
                    CustomizeView()
                } label: {
                    SettingLabel(title: "Personalización", icon: "paintbrush.fill", color: design.accent.color)
                }
                Picker(selection: $language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(verbatim: lang.name).tag(lang)
                    }
                } label: {
                    SettingLabel(title: "Idioma", icon: "globe", color: .blue)
                }
                .id(design.accent) // el color se actualiza al momento
                // Como una fila normal (sin el color de botón)
                .pickerStyle(.navigationLink)
                .onChange(of: language) { _, lang in
                    lang.apply()
                    languageChanged = true
                }
            } header: {
                Text("Apariencia")
            } footer: {
                if languageChanged {
                    Text("Cierra la app del todo y vuelve a abrirla para ver el nuevo idioma.")
                        .foregroundStyle(.orange)
                } else {
                    Text("Pestañas, apartados de Biblioteca, barra, gestos, buscador, letras y colores.")
                }
            }

            // Cómo suena
            Section {
                NavigationLink {
                    PlaybackSettingsView()
                } label: {
                    HStack {
                        SettingLabel(title: "Reproducción", icon: "play.circle.fill", color: .pink)
                        Spacer()
                        Text(PlusStore.shared.isPlus && player.eqSettings.enabled ? player.eqSettings.preset : "")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Sonido")
            } footer: {
                Text("Fundido, sin cortes, ecualizador e igualar volumen.")
            }

            // Cómo se organiza tu música
            Section {
                NavigationLink {
                    LibrarySettingsView()
                } label: {
                    SettingLabel(title: "Álbumes, singles y artistas", icon: "square.stack.fill", color: .teal)
                }
                NavigationLink {
                    ExcludedView()
                } label: {
                    HStack {
                        SettingLabel(title: "Excluir", icon: "eye.slash.fill", color: .gray)
                        Spacer()
                        if !library.excluded.isEmpty {
                            Text("\(library.excluded.count)").foregroundStyle(.secondary)
                        }
                    }
                }
                NavigationLink {
                    CompleteDataView()
                } label: {
                    SettingLabel(title: "Completar con internet", icon: "icloud.and.arrow.down.fill", color: .blue)
                }
                NavigationLink {
                    SampleRateView()
                } label: {
                    SettingLabel(title: "Frecuencia de las canciones", icon: "waveform", color: .orange)
                }
                NavigationLink {
                    QualityView()
                } label: {
                    SettingLabel(title: "Calidad de canciones y carátulas", icon: "star.circle.fill", color: .green)
                }
            } header: {
                Text("Música")
            } footer: {
                Text("Excluir: audios que no quieres ver (notas de voz, pruebas…). Internet: letras, años y carátulas que falten, solo cuando tú lo pidas.")
            }

            Section {
                LabeledContent("Canciones", value: "\(library.songs.count)")
                LabeledContent("Escuchas registradas", value: "\(stats.events.count)")
                // Si el widget puede leer lo que suena (depende de cómo se instaló la app)
                LabeledContent {
                    Text(verbatim: WidgetShared.container != nil ? "✓" : "✗ " + WidgetShared.appGroup)
                        .font(.caption)
                        .multilineTextAlignment(.trailing)
                } label: {
                    Text(verbatim: "Widget")
                }
                Button("Importar canciones desde Archivos") { showImporter = true }
                Button {
                    Task { await library.rescan(force: true) }
                } label: {
                    if library.isScanning {
                        HStack {
                            Text("Leyendo canciones…")
                            Spacer()
                            ProgressView()
                        }
                    } else {
                        Text("Volver a leer las etiquetas de todas las canciones")
                    }
                }
                .disabled(library.isScanning)
            } header: {
                Text("Biblioteca")
            } footer: {
                Text("Una canción cuenta como escuchada cuando oyes al menos la mitad (o 4 minutos si es muy larga).")
            }

            // Lo último: Plus, redes y contacto
            Section {
                NavigationLink {
                    AboutView()
                } label: {
                    SettingLabel(title: "Información", icon: "info.circle.fill", color: .purple)
                }
            } footer: {
                Text("My Music Plus, redes sociales y contacto.")
            }
        }
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(design.prefs.largeTitles ? .large : .inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await library.importFiles(urls) }
            }
        }
    }
}

/// Ajustes › Reproducción
struct PlaybackSettingsView: View {
    @Environment(Router.self) private var router
    @Environment(PlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var analyzing = false
    @State private var analyzedNow = 0

    var body: some View {
        let fade = player.fadeNow
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SettingLabel(title: "Fundido entre canciones", icon: "arrow.triangle.merge", color: .pink, plus: true)
                        Spacer()
                        Text(verbatim: fade == 0 ? loc("Desactivado") : "\(Int(fade)) s")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    // Mientras mueves la barra no se cambia de apartado
                    Slider(value: Binding(get: { fade }, set: { player.setCrossfade($0) }),
                           in: 0...12, step: 1,
                           onEditingChanged: { router.isDraggingControl = $0 })
                }
                .plusLocked()
                Toggle(isOn: Binding(
                    get: { player.gapless },
                    set: { player.setGapless($0) }
                )) {
                    SettingLabel(title: "Sin cortes entre canciones", icon: "waveform", color: .blue)
                }
                NavigationLink {
                    EqualizerView()
                } label: {
                    HStack {
                        SettingLabel(title: "Ecualizador", icon: "slider.vertical.3", color: .purple, plus: true)
                        Spacer()
                        Text(PlusStore.shared.isPlus && player.eqSettings.enabled ? player.eqSettings.preset : loc("Desactivado"))
                            .foregroundStyle(.secondary)
                    }
                }
                .plusLocked()
            } header: {
                Text("Reproducción")
            } footer: {
                Text("Fundido: cuando una canción está acabando, baja de volumen mientras empieza la siguiente. «Sin cortes» enlaza las canciones sin silencio (álbumes en directo, mezclas); solo funciona con el fundido desactivado.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { player.normalizeNow },
                    set: { player.setNormalizeVolume($0) }
                )) {
                    SettingLabel(title: "Igualar volumen", icon: "speaker.wave.2.fill", color: .orange, plus: true)
                }
                .plusLocked()
                if player.normalizeNow {
                    Button {
                        Task { await analyzeLibrary() }
                    } label: {
                        if analyzing {
                            HStack {
                                Text("Midiendo… \(analyzedNow) de \(library.songs.count)")
                                Spacer()
                                ProgressView()
                            }
                        } else {
                            Text("Medir ya toda la biblioteca")
                        }
                    }
                    .disabled(analyzing)
                }
            } header: {
                Text("Volumen")
            } footer: {
                Text("Cada canción se mide una vez y se sube o baja para que todas suenen parecido. Si no mides la biblioteca entera, se va midiendo sola mientras escuchas.")
            }

        }
        .navigationTitle("Reproducción")
        .navigationBarTitleDisplayMode(.inline)
        .swipeBackEnabled()
    }

    private func analyzeLibrary() async {
        analyzing = true
        analyzedNow = 0
        for song in library.songs {
            await LoudnessStore.shared.analyze(songID: song.id, url: song.url)
            analyzedNow += 1
        }
        analyzing = false
    }
}

/// Ajustes › Álbumes, singles y artistas
struct LibrarySettingsView: View {
    @Environment(AppSettings.self) private var design
    @Environment(LibraryStore.self) private var library
    @AppStorage("artistsAlbumFirst") private var albumArtistsFirst = true
    @AppStorage("embedLyrics") private var embedLyrics = true
    @State private var embedProgress: (Int, Int)?
    @State private var embedResult: String?

    /// Escribe en sus archivos todas las letras guardadas en la app
    private func embedAll() async {
        let songs = library.songs.filter { LyricsStore.hasCustom(for: $0.id) }
        var done = 0
        embedResult = nil
        for (i, song) in songs.enumerated() {
            embedProgress = (i + 1, songs.count)
            if let text = try? String(contentsOf: LyricsStore.customFile(for: song.id), encoding: .utf8),
               await EmbeddedLyricsWriter.write(text, to: song.url) {
                done += 1
            }
        }
        embedProgress = nil
        embedResult = loc("Guardadas %lld de %lld letras.", done, songs.count)
    }
    @State private var singlesDraft = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { library.hideSingles },
                    set: { library.setHideSingles($0) }
                )) {
                    SettingLabel(title: "Separar los singles de Álbumes", icon: "square.stack.fill", color: .teal)
                }
                if library.hideSingles {
                    LabeledContent("Nombre del álbum") {
                        TextField("Singles", text: $singlesDraft)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { library.setSinglesName(singlesDraft) }
                            .onAppear { singlesDraft = library.singlesName }
                    }
                    Toggle("Casilla de Singles en Álbumes", isOn: design.binding(\.singlesInAlbums))
                    if design.prefs.singlesInAlbums {
                        Picker("Posición", selection: design.binding(\.singlesAtEnd)) {
                            Text("Al principio").tag(false)
                            Text("Al final").tag(true)
                        }
                        .id(design.accent) // el color se actualiza al momento
                    }
                }
            } header: {
                Text("Singles")
            } footer: {
                Text("Las canciones cuyo álbum se llama así no salen como un álbum más: tienen su propia casilla en Álbumes (si la activas) y su apartado en Biblioteca.")
            }

            Section {
                Picker("Mostrar primero", selection: $albumArtistsFirst) {
                    Text("Artistas de álbum").tag(true)
                    Text("Artistas").tag(false)
                }
                .id(design.accent) // el color se actualiza al momento
                NavigationLink {
                    ArtistExceptionsView()
                } label: {
                    HStack {
                        SettingLabel(title: "Nombres que no se separan", icon: "person.2.fill", color: .indigo)
                        Spacer()
                        Text("\(library.artistExceptions.count)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Artistas")
            } footer: {
                Text("Las colaboraciones («Bruno Mars, Anderson .Paak», «Ye feat. …») se separan en cada artista. Aquí pones los nombres que llevan coma o «&» y son un solo artista, como «Tyler, The Creator».")
            }

            Section {
                Toggle("Guardar la letra dentro del archivo", isOn: $embedLyrics)
                Button {
                    Task { await embedAll() }
                } label: {
                    if let embedProgress {
                        HStack {
                            Text(verbatim: loc("Guardando… %lld de %lld", embedProgress.0, embedProgress.1))
                            Spacer()
                            ProgressView()
                        }
                    } else {
                        Text("Guardar ahora todas las letras en sus archivos")
                    }
                }
                .disabled(embedProgress != nil)
                if let embedResult {
                    Text(verbatim: embedResult).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Letras")
            } footer: {
                Text("Así la letra va con la canción si la pasas a otra app (como Musicolet) o a otro móvil. Funciona con MP3 y M4A.")
            }
        }
        .navigationTitle("Álbumes, singles y artistas")
        .navigationBarTitleDisplayMode(.inline)
        .swipeBackEnabled()
    }
}

/// Lista editable de nombres de artista que no se deben separar
struct ArtistExceptionsView: View {
    @Environment(LibraryStore.self) private var library
    @State private var newName = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Ej.: Tyler, The Creator", text: $newName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button("Añadir", action: add)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .reportsScrollTop()
            } footer: {
                Text("Escríbelo tal cual aparece en las etiquetas. No importa si usas mayúsculas o minúsculas.")
            }

            Section {
                ForEach(library.artistExceptions, id: \.self) { name in
                    Text(name)
                }
                .onDelete { offsets in
                    var list = library.artistExceptions
                    list.remove(atOffsets: offsets)
                    library.setArtistExceptions(list)
                }
            }

            Section {
                Button("Restaurar la lista original") {
                    library.setArtistExceptions(ArtistSplitter.defaultExceptions)
                }
            }
        }
        .navigationTitle("No separar")
        .swipeBackEnabled()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var list = library.artistExceptions
        if !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            list.insert(name, at: 0)
            library.setArtistExceptions(list)
        }
        newName = ""
    }
}

/// Etiqueta de ajuste con icono de color
struct SettingLabel: View {
    let title: String
    let icon: String
    let color: Color
    /// Es de Plus: lleva la etiqueta mientras no lo tengas
    var plus = false

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: icon, color: color, size: 29)
            Text(ui: title)
            if plus { PlusBadge() }
        }
    }
}
