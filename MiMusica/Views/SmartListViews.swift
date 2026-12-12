import SwiftUI

/// Canciones de una lista inteligente (se recalcula sola)
struct SmartListDetailView: View {
    let listID: UUID
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @State private var editing: SmartList?

    var body: some View {
        bodyContent.swipeBackEnabled()
    }

    @ViewBuilder
    private var bodyContent: some View {
        if let list = library.smartLists.first(where: { $0.id == listID }) {
            let songs = library.songs(for: list,
                                      playCounts: stats.playCounts(),
                                      lastPlayed: stats.lastPlayedDates())
            SongListView(title: list.name, songs: songs,
                         emptyText: "Ninguna canción cumple las reglas.")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Editar") { editing = list }
                    }
                }
                .sheet(item: $editing) { list in
                    SmartListEditor(list: list)
                }
        } else {
            ContentUnavailableView("Lista borrada", systemImage: "wand.and.stars")
        }
    }
}

/// Crear o editar una lista inteligente
struct SmartListEditor: View {
    @State var list: SmartList
    @Environment(LibraryStore.self) private var library
    @Environment(StatsStore.self) private var stats
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let preview = library.songs(for: list,
                                    playCounts: stats.playCounts(),
                                    lastPlayed: stats.lastPlayedDates()).count

        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $list.name)
                    Picker("Incluir canciones que cumplan", selection: $list.matchAll) {
                        Text("Todas las reglas").tag(true)
                        Text("Alguna regla").tag(false)
                    }
                }

                Section {
                    ForEach($list.rules) { $rule in
                        RuleEditor(rule: $rule)
                    }
                    .onDelete { list.rules.remove(atOffsets: $0) }
                    Button {
                        list.rules.append(SmartRule())
                    } label: {
                        Label("Añadir regla", systemImage: "plus")
                    }
                } header: {
                    Text("Reglas")
                } footer: {
                    Text("Ejemplos: Género contiene «rap» · Año menos de 2015 · Escuchas menos de 3 · Escuchada hace más de 60 días.")
                }

                Section {
                    Picker("Ordenar por", selection: $list.sort) {
                        ForEach(SmartSort.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Limitar número de canciones", isOn: Binding(
                        get: { list.limit != nil },
                        set: { list.limit = $0 ? 50 : nil }
                    ))
                    if let limit = list.limit {
                        Stepper("\(limit) canciones", value: Binding(
                            get: { limit },
                            set: { list.limit = $0 }
                        ), in: 5...2000, step: 5)
                    }
                } footer: {
                    Text("Ahora mismo cumplen las reglas \(preview) canciones.")
                }
            }
            .navigationTitle(library.smartLists.contains(where: { $0.id == list.id }) ? "Editar lista" : "Nueva lista inteligente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if list.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            list.name = "Lista inteligente"
                        }
                        library.saveSmartList(list)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct RuleEditor: View {
    @Binding var rule: SmartRule

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Campo", selection: $rule.field) {
                    ForEach(SmartField.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                Picker("Condición", selection: $rule.op) {
                    ForEach(rule.field.operators) { op in
                        Text(verbatim: rule.field == .favorite ? (op == .is ? loc("sí") : "no") : op.label).tag(op)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                Spacer(minLength: 0)
            }
            if rule.field.needsValue {
                TextField(rule.field.isNumeric ? "Número" : "Texto", text: $rule.value)
                    .keyboardType(rule.field.isNumeric ? .numbersAndPunctuation : .default)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: rule.field) { _, field in
            if !field.operators.contains(rule.op) { rule.op = field.operators[0] }
        }
    }
}
