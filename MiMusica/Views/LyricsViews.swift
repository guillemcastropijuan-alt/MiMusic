import SwiftUI
import UIKit

/// Cómo se ve la letra (Ajustes › Personalización › Letras)
struct LyricsStyle {
    let size: Int
    let align: LyricsAlign
    let serif: Bool

    init(_ prefs: DesignPrefs) {
        size = prefs.lyricsSize
        align = prefs.lyricsAlign
        serif = prefs.lyricsSerif
    }

    func font(synced: Bool) -> Font {
        let sizes: [CGFloat] = synced ? [20, 26, 32] : [17, 20, 24]
        return .system(size: sizes[min(max(size, 0), 2)], weight: synced ? .bold : .semibold,
                       design: serif ? .serif : .default)
    }

    var frameAlignment: Alignment {
        switch align { case .leading: return .leading; case .center: return .center; case .trailing: return .trailing }
    }

    var textAlignment: TextAlignment {
        switch align { case .leading: return .leading; case .center: return .center; case .trailing: return .trailing }
    }
}

/// Letra de la canción que suena (sincronizada si trae tiempos)
struct LyricsPanel: View {
    @Environment(Router.self) private var awakeRouter
    @Environment(\.appTab) private var awakeTab
    let song: Song
    /// Al tocar la letra normal (sin tiempos) vuelve a la carátula
    var onTapBackground: (() -> Void)? = nil
    @Environment(AppSettings.self) private var design
    @State private var lyrics: Lyrics?
    @State private var loading = true
    @State private var searching = false
    @State private var notFound = false
    @State private var showEditor = false
    @State private var showSync = false
    @State private var showAppearance = false
    @State private var reloadToken = 0

    @ViewBuilder
    private var panelContent: some View {
        let style = LyricsStyle(design.prefs)
        Group {
            if loading {
                ProgressView()
            } else if let lyrics, let lines = lyrics.synced {
                SyncedLyricsView(lines: lines, style: style)
            } else if let lyrics {
                ScrollView {
                    Text(lyrics.text)
                        .font(style.font(synced: false))
                        .multilineTextAlignment(style.textAlignment)
                        .frame(maxWidth: .infinity, alignment: style.frameAlignment)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                        .onTapGesture { onTapBackground?() }
                }
                .scrollIndicators(.hidden)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "quote.bubble").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Esta canción no tiene letra").font(.headline)
                    if notFound {
                        Text("No la he encontrado en internet.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if OnlineLyrics.search {
                        Button {
                            Task { await searchOnline() }
                        } label: {
                            if searching {
                                ProgressView()
                            } else {
                                Label("Buscar en internet", systemImage: "magnifyingglass")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(searching)
                    }
                    Button { showEditor = true } label: {
                        Label("Escribirla yo", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                    if OnlineLyrics.search {
                        Text("Letras de LRCLIB").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if !loading && lyrics != nil {
                Menu {
                    Button { showEditor = true } label: {
                        Label("Editar letra", systemImage: "square.and.pencil")
                    }
                    Button { showSync = true } label: {
                        Label("Sincronizar con la canción", systemImage: "stopwatch")
                    }
                    Button { showAppearance = true } label: {
                        Label("Apariencia de la letra", systemImage: "textformat.size")
                    }
                    Divider()
                    Button(role: .destructive) {
                        Task { await deleteAndSearchAgain() }
                    } label: {
                        Label(OnlineLyrics.search ? LocalizedStringKey("Borrar letra y buscar otra") : LocalizedStringKey("Borrar letra"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .offset(y: -10)
            }
        }
        .task(id: "\(song.id)#\(reloadToken)") {
            loading = true
            notFound = false
            lyrics = await LyricsStore.load(for: song)
            loading = false
        }
        .sheet(isPresented: $showEditor, onDismiss: { reloadToken += 1 }) {
            LyricsEditorSheet(song: song, initialText: lyrics?.text ?? "")
        }
        .fullScreenCover(isPresented: $showSync, onDismiss: { reloadToken += 1 }) {
            LyricsSyncEditor(song: song, text: lyrics?.text ?? "")
        }
        .sheet(isPresented: $showAppearance) {
            LyricsAppearanceSheet()
        }
    }
    var body: some View {
        panelContent
            // Con la letra a la vista la pantalla no se apaga sola
            // (los apartados siguen montados al cambiar de pestaña, así que se mira la pestaña)
            .onAppear { ScreenAwake.lyricsVisible = awakeRouter.tab == awakeTab }
            .onChange(of: awakeRouter.tab) { _, t in ScreenAwake.lyricsVisible = t == awakeTab }
            .onDisappear { ScreenAwake.lyricsVisible = false }
    }


    private func searchOnline() async {
        searching = true
        if let text = await LyricsStore.fetchOnline(for: song) {
            LyricsStore.saveCustom(text, for: song.id)
            reloadToken += 1
        } else {
            notFound = true
        }
        searching = false
    }

    /// Si la letra está mal: se borra (también la del archivo) y se busca otra en internet
    private func deleteAndSearchAgain() async {
        let old = lyrics.map { LyricsStore.plainText($0.text) }
        LyricsStore.delete(for: song.id)
        lyrics = nil
        guard OnlineLyrics.search else {
            reloadToken += 1
            return
        }
        searching = true
        if let text = await LyricsStore.fetchOnline(for: song), LyricsStore.plainText(text) != old {
            LyricsStore.saveCustom(text, for: song.id)
        } else {
            notFound = true
        }
        searching = false
        reloadToken += 1
    }
}

/// Letra con tiempos: resalta la línea actual y se desplaza sola. Toca una línea para saltar ahí.
struct SyncedLyricsView: View {
    let lines: [LyricLine]
    var style: LyricsStyle
    @Environment(PlayerManager.self) private var player

    var body: some View {
        let time = player.currentTime + 0.3
        let currentIndex = lines.lastIndex(where: { $0.time <= time })
        let currentID = currentIndex.map { lines[$0].id }

        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(lines) { line in
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(style.font(synced: true))
                            .multilineTextAlignment(style.textAlignment)
                            .foregroundStyle(line.id == currentID ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.secondary.opacity(0.6)))
                            .frame(maxWidth: .infinity, alignment: style.frameAlignment)
                            .contentShape(Rectangle())
                            .onTapGesture { player.seek(to: line.time) }
                            .id(line.id)
                    }
                }
                // Los primeros versos empiezan arriba (sin hueco); abajo hay sitio para que
                // los últimos también puedan subir
                .padding(.top, 12)
                .padding(.bottom, 260)
            }
            .scrollIndicators(.hidden)
            .onChange(of: currentID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo(newID, anchor: UnitPoint(x: 0.5, y: 0.3))
                }
            }
            .onAppear {
                if let currentID { proxy.scrollTo(currentID, anchor: UnitPoint(x: 0.5, y: 0.3)) }
            }
        }
    }
}

/// Tamaño, posición y fuente de la letra
struct LyricsAppearanceSheet: View {
    @Environment(AppSettings.self) private var design
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LyricsAppearanceControls()
                .padding(20)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Apariencia de la letra")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Hecho") { dismiss() }
                    }
                }
        }
        .presentationDetents([.height(320)])
    }
}

/// Los tres selectores (también salen en Personalización)
struct LyricsAppearanceControls: View {
    @Environment(AppSettings.self) private var design

    var body: some View {
        VStack(spacing: 14) {
            Picker("Tamaño", selection: design.binding(\.lyricsSize)) {
                Image(systemName: "textformat.size.smaller").tag(0)
                Image(systemName: "textformat.size").tag(1)
                Image(systemName: "textformat.size.larger").tag(2)
            }
            .id(design.accent) // el color se actualiza al momento
            .pickerStyle(.segmented)
            Picker("Posición", selection: design.binding(\.lyricsAlign)) {
                Image(systemName: "text.alignleft").tag(LyricsAlign.leading)
                Image(systemName: "text.aligncenter").tag(LyricsAlign.center)
                Image(systemName: "text.alignright").tag(LyricsAlign.trailing)
            }
            .id(design.accent) // el color se actualiza al momento
            .pickerStyle(.segmented)
            Picker("Fuente", selection: design.binding(\.lyricsSerif)) {
                Text("Abc").font(.system(.body, design: .default)).tag(false)
                Text("Abc").font(.system(.body, design: .serif)).tag(true)
            }
            .id(design.accent) // el color se actualiza al momento
            .pickerStyle(.segmented)
            Text("Así se verá la letra")
                .font(LyricsStyle(design.prefs).font(synced: true))
                .multilineTextAlignment(LyricsStyle(design.prefs).textAlignment)
                .frame(maxWidth: .infinity, alignment: LyricsStyle(design.prefs).frameAlignment)
                .padding(.top, 6)
        }
    }
}

/// Sincronizar la letra mientras suena: cada verso con su momento de la canción.
/// Pulsa «Marcar» justo cuando empieza el verso seleccionado; pasa solo al siguiente.
struct LyricsSyncEditor: View {
    let song: Song
    @Environment(PlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss

    private struct Line: Identifiable {
        let id = UUID()
        var time: Double?
        var text: String
    }

    @State private var lines: [Line]
    @State private var selected = 0

    init(song: Song, text: String) {
        self.song = song
        var result: [Line] = []
        if let synced = LyricsStore.parseLRC(text) {
            result = synced.map { Line(time: $0.time, text: $0.text) }
        } else {
            result = LyricsStore.plainText(text)
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { Line(time: nil, text: $0) }
        }
        _lines = State(initialValue: result)
        _selected = State(initialValue: result.firstIndex { $0.time == nil } ?? 0)
    }

    private var isThisSong: Bool { player.current?.id == song.id }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !isThisSong {
                    Text("Pon esta canción para sincronizar la letra.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(8)
                }
                ScrollViewReader { proxy in
                    List {
                        ForEach(lines.indices, id: \.self) { i in
                            row(i)
                                .id(i)
                                .listRowBackground(i == selected ? Color.brand.opacity(0.15) : Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selected) { _, new in
                        withAnimation { proxy.scrollTo(new, anchor: .center) }
                    }
                }
                controls
            }
            .navigationTitle(song.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(lines.allSatisfy { $0.time == nil })
                }
            }
        }
    }

    private func row(_ i: Int) -> some View {
        HStack(spacing: 10) {
            // Toca el cronómetro: este verso empieza ahora
            Button {
                stamp(i)
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "stopwatch")
                    Text(lines[i].time.map(Self.format) ?? "--:--")
                        .font(.caption.monospacedDigit())
                }
                .frame(width: 64)
                .foregroundStyle(lines[i].time == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            .buttonStyle(.borderless)
            .disabled(!isThisSong)

            Text(lines[i].text.isEmpty ? "♪" : lines[i].text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { selected = i }

            if let t = lines[i].time {
                Button { player.seek(to: max(0, t - 1)) } label: {
                    Image(systemName: "play.fill").font(.caption)
                }
                .buttonStyle(.borderless)
                .disabled(!isThisSong)
            }
        }
        .padding(.vertical, 4)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            ScrubBar(time: player.currentTime, total: player.duration) { player.seek(to: $0) }
                .disabled(!isThisSong)
            HStack(spacing: 14) {
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 44, height: 40)
                }
                .buttonStyle(.bordered)
                Button { player.seek(to: max(0, player.currentTime - 3)) } label: {
                    Image(systemName: "gobackward.5").frame(width: 34, height: 40)
                }
                .buttonStyle(.bordered)
                Button { player.seek(to: player.currentTime + 3) } label: {
                    Image(systemName: "goforward.5").frame(width: 34, height: 40)
                }
                .buttonStyle(.bordered)
                Text(Self.format(player.currentTime))
                    .font(.headline.monospacedDigit())
                    .frame(maxWidth: .infinity)
                Button {
                    stamp(selected)
                } label: {
                    Label("Marcar", systemImage: "stopwatch.fill")
                        .frame(height: 40)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isThisSong || lines.isEmpty)
            }
            .disabled(!isThisSong)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func stamp(_ i: Int) {
        guard lines.indices.contains(i) else { return }
        lines[i].time = max(0, player.currentTime - 0.15)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if i + 1 < lines.count { selected = i + 1 }
    }

    private func save() {
        let lrc = LyricsStore.makeLRC(lines.map { (time: $0.time, text: $0.text) })
        LyricsStore.saveCustom(lrc, for: song.id)
        dismiss()
    }

    static func format(_ t: Double) -> String {
        let m = Int(t) / 60
        let s = t - Double(m * 60)
        return String(format: "%d:%05.2f", m, s)
    }
}

/// Editor de letra: escribir, pegar o buscar en internet
struct LyricsEditorSheet: View {
    let song: Song
    @State private var text: String
    @State private var searching = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    init(song: Song, initialText: String) {
        self.song = song
        _text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .font(.body)
                    .padding(.horizontal, 12)
                Text(verbatim: message.map { loc($0) } ?? loc("Puedes pegar letras con tiempos tipo [01:23.45] para que vayan sincronizadas. Si guardas la letra vacía, vuelve a usarse la que trae el archivo."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            .navigationTitle(song.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        LyricsStore.saveCustom(text, for: song.id)
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if OnlineLyrics.search {
                        Button {
                            Task {
                                searching = true
                                if let found = await LyricsStore.fetchOnline(for: song) {
                                    text = found
                                    message = "Letra encontrada. Revísala y pulsa Guardar."
                                } else {
                                    message = "No la he encontrado en internet."
                                }
                                searching = false
                            }
                        } label: {
                            Label("Buscar", systemImage: "magnifyingglass")
                        }
                        .disabled(searching)
                        Spacer()
                    }
                    Button {
                        if let pasted = UIPasteboard.general.string { text = pasted }
                    } label: {
                        Label("Pegar", systemImage: "doc.on.clipboard")
                    }
                    Spacer()
                    Button(role: .destructive) { text = "" } label: {
                        Label("Vaciar", systemImage: "trash")
                    }
                }
            }
        }
    }
}


/// Mantiene la pantalla encendida mientras se ve la letra
@MainActor
enum ScreenAwake {
    static var lyricsVisible = false {
        didSet {
            // Si se está completando con internet, eso ya la mantiene encendida
            if !OnlineFiller.shared.isRunning {
                UIApplication.shared.isIdleTimerDisabled = lyricsVisible
            }
        }
    }
}
