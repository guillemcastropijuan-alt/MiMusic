import SwiftUI
import PhotosUI

/// Cambiar la carátula de una canción o de un álbum entero por una foto del iPhone
struct ArtworkEditorSheet: View {
    let songs: [Song]
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var working = false

    private var ids: [String] { songs.map(\.id) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ArtworkView(song: songs.first, size: 200, cornerRadius: 16)
                    .shadow(radius: 12)
                    .padding(.top, 20)
                Text(verbatim: songs.count == 1 ? (songs.first?.title ?? "") : loc("%lld canciones", songs.count))
                    .font(.headline)
                PhotosPicker(selection: $item, matching: .images) {
                    Label("Elegir foto", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(working)
                if library.hasCustomArtwork(ids) {
                    Button(role: .destructive) {
                        Task {
                            working = true
                            await library.removeCustomArtwork(for: ids)
                            working = false
                            dismiss()
                        }
                    } label: {
                        Label("Volver a la carátula original", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                if working { ProgressView() }
                Spacer()
            }
            .padding(.horizontal, 24)
            .navigationTitle(songs.count == 1 ? "Carátula de la canción" : "Carátula del álbum")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onChange(of: item) { _, newItem in
                guard let newItem else { return }
                Task {
                    working = true
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await library.setCustomArtwork(data, for: ids)
                    }
                    working = false
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
