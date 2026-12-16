import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum ImportMode {
    case backup, movements
}

struct PendingImport: Identifiable {
    let id = UUID()
    let parsed: ParsedImport
    let fileName: String
}

struct DataView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currencyCode") private var currencyCode = "MXN"

    @State private var jsonURL: URL?
    @State private var csvURL: URL?
    @State private var importing = false
    @State private var importMode: ImportMode = .backup
    @State private var pending: Backup?
    @State private var pendingImport: PendingImport?
    @State private var message: String?

    private let currencies = ["MXN", "USD", "EUR", "BRL", "COP", "ARS", "CLP", "PEN", "GBP"]

    var body: some View {
        List {
            Section("Moneda") {
                Picker("Moneda", selection: $currencyCode) {
                    ForEach(currencies, id: \.self) { Text($0).tag($0) }
                }
            }

            Section {
                Button("Importar desde CSV o Excel (.xlsx)") {
                    importMode = .movements
                    importing = true
                }
            } header: {
                Text("Importar movimientos")
            } footer: {
                Text("Formato: Fecha, Descripción, Valor, Cuenta, Categoria, Subcategoria, Tags (como el informe de Mobills). Valores negativos = gasto, positivos = ingreso.")
            }

            Section {
                Button("Crear respaldo completo (JSON)") {
                    do {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("finanzas-respaldo-\(stamp()).json")
                        try BackupIO.jsonData(context).write(to: url, options: .atomic)
                        jsonURL = url
                    } catch {
                        message = "No se pudo crear el respaldo: \(error.localizedDescription)"
                    }
                }
                if let url = jsonURL {
                    ShareLink(item: url) {
                        Label("Guardar o compartir respaldo", systemImage: "square.and.arrow.up")
                    }
                }

                Button("Restaurar respaldo (JSON)") {
                    importMode = .backup
                    importing = true
                }
            } header: {
                Text("Respaldo")
            } footer: {
                Text("Guarda el respaldo en Archivos o iCloud Drive con regularidad. Si reinstalas la app en LiveContainer, los datos locales pueden perderse.")
            }

            Section("Exportar a hoja de cálculo") {
                Button("Crear CSV de movimientos") {
                    do {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("finanzas-movimientos-\(stamp()).csv")
                        try BackupIO.csv(context).write(to: url, atomically: true, encoding: .utf8)
                        csvURL = url
                    } catch {
                        message = "No se pudo crear el CSV: \(error.localizedDescription)"
                    }
                }
                if let url = csvURL {
                    ShareLink(item: url) {
                        Label("Guardar o compartir CSV", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .navigationTitle("Datos y ajustes")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    if importMode == .backup {
                        pending = try BackupIO.decode(data)
                    } else {
                        let parsed = try ImportParser.parse(data, fileName: url.lastPathComponent)
                        pendingImport = PendingImport(parsed: parsed, fileName: url.lastPathComponent)
                    }
                } catch {
                    message = "No se pudo leer el archivo: \(error.localizedDescription)"
                }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .sheet(item: $pendingImport) { p in
            ImportSheet(parsed: p.parsed, fileName: p.fileName) { msg in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { message = msg }
            }
        }
        .confirmationDialog(
            "¿Reemplazar todos los datos?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible
        ) {
            Button("Reemplazar con el respaldo", role: .destructive) {
                if let p = pending {
                    do {
                        try BackupIO.restore(p, into: context)
                        message = "Respaldo restaurado."
                    } catch {
                        message = "No se pudo restaurar: \(error.localizedDescription)"
                    }
                }
                pending = nil
            }
            Button("Cancelar", role: .cancel) { pending = nil }
        } message: {
            Text("Se borrará lo que hay ahora en la app y se cargará el contenido del respaldo.")
        }
        .alert("Aviso",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
