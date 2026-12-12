import SwiftUI
import UIKit

/// Letra de la canción que suena (sincronizada si trae tiempos)
struct LyricsPanel: View {
    let song: Song
    /// Al tocar la letra normal (sin tiempos) vuelve a la carátula
    var onTapBackground: (() -> Void)? = nil
    @State private var lyrics: Lyrics?
    @State private var loading = true
    @State private var searching = false
    @State private var notFound = false
    @State private var showEditor = false
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if loading {
                ProgressView()
            } else if let lyrics, let lines = lyrics.synced {
                SyncedLyricsView(lines: lines)
            } else if let lyrics {
                ScrollView {
                    Text(lyrics.text)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                    Button { showEditor = true } label: {
                        Label("Escribirla yo", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if !loading && lyrics != nil {
                Button { showEditor = true } label: {
                    Image(systemName: "pencil")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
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
}

/// Letra con tiempos: resalta la línea actual y se desplaza sola. Toca una línea para saltar ahí.
struct SyncedLyricsView: View {
    let lines: [LyricLine]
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
                            .font(.title2.weight(.bold))
                            .foregroundStyle(line.id == currentID ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.secondary.opacity(0.6)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { player.seek(to: line.time) }
                            .id(line.id)
                    }
                }
                .padding(.vertical, 140)
            }
            .scrollIndicators(.hidden)
            .onChange(of: currentID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
            .onAppear {
                if let currentID { proxy.scrollTo(currentID, anchor: .center) }
            }
        }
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
