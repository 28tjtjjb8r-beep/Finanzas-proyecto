import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - Recurrentes

struct RecurringView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Recurring.nextDate) private var items: [Recurring]
    @State private var showNew = false
    @State private var editing: Recurring?

    var body: some View {
        List {
            ForEach(items) { r in
                Button { editing = r } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(!r.note.isEmpty ? r.note : (r.kind == .transfer ? "Transferencia" : (r.category?.name ?? "Sin categoría")))
                                .foregroundStyle(.primary)
                            Text("\(r.frequency.label) · próxima: \(r.nextDate.formatted(date: .abbreviated, time: .omitted))\(r.active ? "" : " · pausada")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(r.amount.money)
                            .bold()
                            .foregroundStyle(r.kind == .income ? Color.green : (r.kind == .expense ? Color.red : Color.blue))
                    }
                }
            }
            .onDelete { idx in
                for i in idx { context.delete(items[i]) }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Sin recurrentes",
                                       systemImage: "repeat",
                                       description: Text("Alquiler, suscripciones, sueldo… se registran solos en su fecha."))
            }
        }
        .navigationTitle("Recurrentes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showNew) { RecurringForm() }
        .sheet(item: $editing) { RecurringForm(item: $0) }
    }
}

struct RecurringForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.name) private var categories: [Category]

    var item: Recurring?
    @State private var kind: TxKind
    @State private var amountText: String
    @State private var note: String
    @State private var account: Account?
    @State private var toAccount: Account?
    @State private var category: Category?
    @State private var frequency: Frequency
    @State private var nextDate: Date
    @State private var active: Bool

    init(item: Recurring? = nil) {
        self.item = item
        _kind = State(initialValue: item?.kind ?? .expense)
        _amountText = State(initialValue: item.map { String($0.amount) } ?? "")
        _note = State(initialValue: item?.note ?? "")
        _account = State(initialValue: item?.account)
        _toAccount = State(initialValue: item?.toAccount)
        _category = State(initialValue: item?.category)
        _frequency = State(initialValue: item?.frequency ?? .monthly)
        _nextDate = State(initialValue: item?.nextDate ?? Date())
        _active = State(initialValue: item?.active ?? true)
    }

    private var amount: Double? {
        guard let v = parseAmount(amountText), v > 0 else { return nil }
        return v
    }

    private var canSave: Bool {
        guard amount != nil, account != nil else { return false }
        if kind == .transfer {
            guard let t = toAccount else { return false }
            return t.persistentModelID != account?.persistentModelID
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tipo", selection: $kind) {
                    ForEach(TxKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                Section {
                    TextField("Monto", text: $amountText).keyboardType(.decimalPad)
                    TextField("Nota (ej. Netflix)", text: $note)
                }

                Section {
                    Picker(kind == .transfer ? "Desde" : "Cuenta", selection: $account) {
                        Text("Elegir").tag(Account?.none)
                        ForEach(accounts) { a in Text(a.name).tag(Optional(a)) }
                    }
                    if kind == .transfer {
                        Picker("Hacia", selection: $toAccount) {
                            Text("Elegir").tag(Account?.none)
                            ForEach(accounts) { a in Text(a.name).tag(Optional(a)) }
                        }
                    } else {
                        Picker("Categoría", selection: $category) {
                            Text("Sin categoría").tag(Category?.none)
                            ForEach(categories.filter { $0.isIncome == (kind == .income) }) { c in
                                Label(c.name, systemImage: c.icon).tag(Optional(c))
                            }
                        }
                    }
                }

                Section {
                    Picker("Frecuencia", selection: $frequency) {
                        ForEach(Frequency.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    DatePicker("Próxima fecha", selection: $nextDate, displayedComponents: .date)
                    Toggle("Activa", isOn: $active)
                } footer: {
                    Text("Al abrir la app se crean los movimientos de las fechas que ya pasaron.")
                }
            }
            .navigationTitle(item == nil ? "Nueva recurrente" : "Editar recurrente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }.disabled(!canSave)
                }
            }
            .onAppear {
                if account == nil {
                    account = accounts.first(where: { $0.includeInTotal }) ?? accounts.first
                }
            }
            .onChange(of: kind) { _, newKind in
                category = nil
                if newKind == .transfer && toAccount == nil {
                    toAccount = accounts.first { $0.persistentModelID != account?.persistentModelID }
                }
            }
        }
    }

    private func save() {
        guard let amt = amount, let acc = account else { return }
        if let r = item {
            r.amount = amt
            r.kind = kind
            r.note = note
            r.account = acc
            r.toAccount = kind == .transfer ? toAccount : nil
            r.category = kind == .transfer ? nil : category
            r.frequency = frequency
            r.nextDate = nextDate
            r.active = active
        } else {
            context.insert(Recurring(amount: amt, kind: kind, note: note, account: acc,
                                     toAccount: kind == .transfer ? toAccount : nil,
                                     category: kind == .transfer ? nil : category,
                                     frequency: frequency, nextDate: nextDate, active: active))
        }
        dismiss()
        processRecurring(context)
    }
}

// MARK: - Categorías

struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Category.name) private var categories: [Category]
    @State private var showNew = false
    @State private var editing: Category?

    var body: some View {
        List {
            Section("Gastos") {
                ForEach(categories.filter { !$0.isIncome }) { row($0) }
            }
            Section("Ingresos") {
                ForEach(categories.filter { $0.isIncome }) { row($0) }
            }
        }
        .navigationTitle("Categorías")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showNew) { CategoryForm() }
        .sheet(item: $editing) { CategoryForm(category: $0) }
    }

    @ViewBuilder
    private func row(_ c: Category) -> some View {
        Button { editing = c } label: {
            Label {
                Text(c.name).foregroundStyle(.primary)
            } icon: {
                Image(systemName: c.icon).foregroundStyle(Color(hex: c.colorHex))
            }
        }
        .swipeActions {
            Button(role: .destructive) { delete(c) } label: {
                Label("Eliminar", systemImage: "trash")
            }
        }
    }

    private func delete(_ c: Category) {
        let id = c.persistentModelID
        let budgets = (try? context.fetch(FetchDescriptor<Budget>())) ?? []
        for b in budgets where b.category?.persistentModelID == id { context.delete(b) }
        context.delete(c)
    }
}

struct CategoryForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var category: Category?
    @State private var name: String
    @State private var icon: String
    @State private var colorHex: String
    @State private var isIncome: Bool

    private let icons = ["fork.knife", "cart.fill", "car.fill", "bus.fill", "house.fill", "cross.case.fill",
                         "gamecontroller.fill", "bag.fill", "bolt.fill", "book.fill", "gift.fill", "airplane",
                         "pawprint.fill", "tshirt.fill", "wifi", "phone.fill", "banknote.fill", "plus.circle.fill",
                         "creditcard.fill", "heart.fill", "cup.and.saucer.fill", "film.fill",
                         "wrench.and.screwdriver.fill", "ellipsis.circle.fill"]

    init(category: Category? = nil) {
        self.category = category
        _name = State(initialValue: category?.name ?? "")
        _icon = State(initialValue: category?.icon ?? "tag.fill")
        _colorHex = State(initialValue: category?.colorHex ?? appPalette[0])
        _isIncome = State(initialValue: category?.isIncome ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre", text: $name)
                Picker("Tipo", selection: $isIncome) {
                    Text("Gasto").tag(false)
                    Text("Ingreso").tag(true)
                }
                .pickerStyle(.segmented)

                Section("Icono") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                        ForEach(icons, id: \.self) { i in
                            Image(systemName: i)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .foregroundStyle(Color(hex: colorHex))
                                .background(icon == i ? Color(hex: colorHex).opacity(0.25) : Color.clear, in: Circle())
                                .onTapGesture { icon = i }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Color") { PalettePicker(selection: $colorHex) }
            }
            .navigationTitle(category == nil ? "Nueva categoría" : "Editar categoría")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let c = category {
            c.name = n
            c.icon = icon
            c.colorHex = colorHex
            c.isIncome = isIncome
        } else {
            context.insert(Category(name: n, icon: icon, colorHex: colorHex, isIncome: isIncome))
        }
        dismiss()
    }
}

// MARK: - Datos y ajustes

struct DataView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("currencyCode") private var currencyCode = "MXN"

    @State private var jsonURL: URL?
    @State private var csvURL: URL?
    @State private var importing = false
    @State private var pending: Backup?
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

                Button("Importar respaldo (JSON)") { importing = true }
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
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    pending = try BackupIO.decode(try Data(contentsOf: url))
                } catch {
                    message = "No se pudo leer el archivo: \(error.localizedDescription)"
                }
            case .failure(let error):
                message = error.localizedDescription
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
