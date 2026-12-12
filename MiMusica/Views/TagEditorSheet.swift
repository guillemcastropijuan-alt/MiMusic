import SwiftUI

/// Editor de etiquetas para una canción o varias a la vez (un álbum entero, por ejemplo).
/// Los cambios se guardan en la app; el archivo de música no se toca.
struct TagEditorSheet: View {
    let songs: [Song]
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var values: [TagField: String] = [:]
    @State private var initial: [TagField: String] = [:]
    @State private var mixed: Set<TagField> = []
    @State private var saving = false

    private var fields: [TagField] {
        songs.count == 1 ? TagField.allCases : [.artist, .albumArtist, .album, .discNumber, .year, .genre]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(fields) { field in
                        LabeledContent(field.label) {
                            TextField(mixed.contains(field) ? "Varios" : "—", text: binding(field))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(field.isNumber ? .numberPad : .default)
                                .autocorrectionDisabled()
                        }
                    }
                } header: {
                    Text(verbatim: songs.count == 1 ? (songs.first?.title ?? "") : loc("%lld canciones", songs.count))
                } footer: {
                    Text(songs.count == 1
                         ? "Si dejas un campo vacío, vuelve a usarse lo que pone el archivo."
                         : "Solo se cambian los campos que toques. Los que pongan «Varios» se quedan como están en cada canción si no escribes nada.")
                }

                if songs.contains(where: { library.hasTagEdits($0) }) {
                    Section {
                        Button("Deshacer mis cambios y usar lo del archivo", role: .destructive) {
                            save(resetAll: true)
                        }
                    }
                }
            }
            .navigationTitle("Editar etiquetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Guardar") { save(resetAll: false) }
                    }
                }
            }
            .disabled(saving)
            .onAppear(perform: load)
        }
    }

    private func binding(_ field: TagField) -> Binding<String> {
        Binding(get: { values[field] ?? "" }, set: { values[field] = $0 })
    }

    private func load() {
        for field in fields {
            let distinct = Set(songs.map { field.value(of: $0) })
            if distinct.count == 1 {
                initial[field] = distinct.first ?? ""
            } else {
                initial[field] = ""
                mixed.insert(field)
            }
        }
        values = initial
    }

    private func save(resetAll: Bool) {
        var changes: [TagField: String] = [:]
        if resetAll {
            for field in TagField.allCases { changes[field] = "" }
        } else {
            for field in fields where (values[field] ?? "") != (initial[field] ?? "") {
                changes[field] = values[field] ?? ""
            }
        }
        guard !changes.isEmpty else { dismiss(); return }
        saving = true
        Task {
            await library.updateTags(changes, for: songs.map(\.id))
            saving = false
            dismiss()
        }
    }
}
