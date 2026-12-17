import SwiftUI
import SwiftData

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
    @State private var showPicker = false
    @State private var importMode: ImportMode = .backup
    @State private var pending: Backup?
    @State private var pendingImport: PendingImport?
    @State private var message: String?
    @State private var confirmWipeMoves = false
    @State private var confirmWipeAll = false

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
                    showPicker = true
                }
            } header: {
                Text("Importar movimientos")
            } footer: {
                Text("Columnas: Fecha, Descripción, Valor, Cuenta, Categoria, Subcategoria, Tags (como el informe de Mobills). Valores negativos = gasto, positivos = ingreso.")
            }

            Section {
                Button("Crear CSV de movimientos") {
                    do {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("INFORMES_TRANSACCIONES_\(stamp()).csv")
                        try BackupIO.csvData(context).write(to: url, options: .atomic)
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
            } header: {
                Text("Exportar movimientos")
            } footer: {
                Text("Mismas columnas y orden que el informe original: Fecha, Descripción, Valor, Cuenta, Categoria, Subcategoria, Tags. Las transferencias salen como dos filas (una negativa y una positiva).")
            }

            Section {
                NavigationLink {
                    AutoBackupView()
                } label: {
                    Label("Respaldo automático", systemImage: "externaldrive.badge.timemachine")
                }
            } footer: {
                Text("Synology NAS, Dropbox, Google Drive o iCloud Drive.")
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
                    showPicker = true
                }
            } header: {
                Text("Respaldo")
            } footer: {
                Text("Guarda el respaldo en Archivos o iCloud Drive con regularidad. Si reinstalas la app en LiveContainer, los datos locales pueden perderse.")
            }

            Section {
                Button("Borrar todos los movimientos", role: .destructive) { confirmWipeMoves = true }
                Button("Borrar toda la información", role: .destructive) { confirmWipeAll = true }
            } header: {
                Text("Borrar información")
            } footer: {
                Text("«Movimientos» conserva tus cuentas, categorías y presupuestos. «Toda la información» deja la app como nueva. Haz un respaldo antes: no se puede deshacer.")
            }
        }
        .navigationTitle("Datos y ajustes")
        .sheet(isPresented: $showPicker) {
            DocumentPicker(types: [.item],
                           onPick: { url in
                               showPicker = false
                               handlePicked(url)
                           },
                           onCancel: { showPicker = false })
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
        .confirmationDialog("¿Borrar todos los movimientos?",
                            isPresented: $confirmWipeMoves, titleVisibility: .visible) {
            Button("Borrar movimientos", role: .destructive) {
                do {
                    try BackupIO.wipeMovements(context)
                    message = "Se borraron todos los movimientos."
                } catch {
                    message = "No se pudo borrar: \(error.localizedDescription)"
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se conservan cuentas, categorías y presupuestos. Los saldos de las cuentas vuelven a 0.")
        }
        .confirmationDialog("¿Borrar toda la información?",
                            isPresented: $confirmWipeAll, titleVisibility: .visible) {
            Button("Borrar todo", role: .destructive) {
                do {
                    try BackupIO.wipeAll(context)
                    message = "Se borró toda la información."
                } catch {
                    message = "No se pudo borrar: \(error.localizedDescription)"
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borran movimientos, cuentas, categorías, presupuestos y series. No se puede deshacer.")
        }
        .alert("Aviso",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func handlePicked(_ url: URL) {
        let mode = importMode
        let name = url.lastPathComponent
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            message = "No se pudo leer el archivo: \(error.localizedDescription)"
            return
        }
        // Se espera a que se cierre el selector antes de mostrar lo siguiente.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            do {
                if mode == .backup {
                    pending = try BackupIO.decode(data)
                } else {
                    let parsed = try ImportParser.parse(data, fileName: name)
                    pendingImport = PendingImport(parsed: parsed, fileName: name)
                }
            } catch {
                message = "No se pudo leer el archivo: \(error.localizedDescription)"
            }
        }
    }

    private func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
