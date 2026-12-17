import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

// MARK: - Selector de archivos (copia el archivo, no depende de permisos de seguridad)

struct DocumentPicker: UIViewControllerRepresentable {
    var types: [UTType] = [.item]
    var asCopy: Bool = true
    var onPick: (URL) -> Void
    var onCancel: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: asCopy)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

// MARK: - Selector de categoría con subcategorías

struct CategoryPickerSheet: View {
    let isIncome: Bool
    var allowSub: Bool = true
    @Binding var category: Category?
    @Binding var subcategory: String

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.name) private var all: [Category]
    @State private var addingFor: Category?
    @State private var newSub = ""

    private var cats: [Category] { all.filter { $0.isIncome == isIncome } }

    private func isSelected(_ c: Category, _ sub: String) -> Bool {
        category?.persistentModelID == c.persistentModelID && subcategory == sub
    }

    var body: some View {
        NavigationStack {
            List {
                noneRow
                ForEach(cats) { c in
                    categoryRow(c)
                    if allowSub {
                        ForEach(c.subcategories.sorted(), id: \.self) { s in
                            subRow(c, s)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Categoría")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
            .alert("Nueva subcategoría",
                   isPresented: Binding(get: { addingFor != nil },
                                        set: { if !$0 { addingFor = nil } })) {
                TextField("Nombre", text: $newSub)
                Button("Agregar") { addSub() }
                Button("Cancelar", role: .cancel) { newSub = "" }
            } message: {
                Text(addingFor?.name ?? "")
            }
        }
    }

    private var noneRow: some View {
        Button {
            category = nil
            subcategory = ""
            dismiss()
        } label: {
            HStack(spacing: 14) {
                IconBubble(icon: "questionmark", color: .gray, size: 38)
                Text("Sin categoría").foregroundStyle(.primary)
                Spacer()
                if category == nil {
                    Image(systemName: "checkmark").foregroundStyle(Theme.purple)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func categoryRow(_ c: Category) -> some View {
        HStack(spacing: 14) {
            Button {
                category = c
                subcategory = ""
                dismiss()
            } label: {
                HStack(spacing: 14) {
                    IconBubble(icon: c.icon, color: Color(hex: c.colorHex), size: 38)
                    Text(c.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Spacer()
                    if isSelected(c, "") {
                        Image(systemName: "checkmark").foregroundStyle(Theme.purple)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)

            if allowSub {
                Button {
                    newSub = ""
                    addingFor = c
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func subRow(_ c: Category, _ s: String) -> some View {
        Button {
            category = c
            subcategory = s
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Circle().fill(Color(hex: c.colorHex)).frame(width: 10, height: 10)
                Text(s).foregroundStyle(.primary)
                Spacer()
                if isSelected(c, s) {
                    Image(systemName: "checkmark").foregroundStyle(Theme.purple)
                }
            }
            .padding(.leading, 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addSub() {
        let name = newSub.trimmingCharacters(in: .whitespaces)
        guard let c = addingFor, !name.isEmpty else { return }
        if !c.subcategories.contains(name) { c.subcategories.append(name) }
        category = c
        subcategory = name
        newSub = ""
        addingFor = nil
        dismiss()
    }
}

// MARK: - Etiquetas

struct TagsSheet: View {
    @Binding var tags: [String]
    @Environment(\.dismiss) private var dismiss
    @Query private var moves: [Movement]
    @State private var newTag = ""

    private var known: [String] {
        var set = Set<String>()
        for m in moves {
            for t in m.tagList { set.insert(t) }
        }
        for t in tags { set.insert(t) }
        return set.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Nueva etiqueta", text: $newTag)
                            .onSubmit { add() }
                        Button("Agregar") { add() }
                            .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Etiquetas") {
                    if known.isEmpty {
                        Text("Aún no tienes etiquetas").foregroundStyle(.secondary)
                    }
                    ForEach(known, id: \.self) { t in
                        Button { toggle(t) } label: {
                            HStack {
                                Image(systemName: "tag.fill").foregroundStyle(Theme.purple)
                                Text(t).foregroundStyle(.primary)
                                Spacer()
                                if tags.contains(t) {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.purple)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Etiquetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
    }

    private func toggle(_ t: String) {
        if let i = tags.firstIndex(of: t) {
            tags.remove(at: i)
        } else {
            tags.append(t)
        }
    }

    private func add() {
        let t = newTag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: " ")
        guard !t.isEmpty else { return }
        if !tags.contains(t) { tags.append(t) }
        newTag = ""
    }
}
