import SwiftUI
import SwiftData

// MARK: - Series repetidas

struct RecurringView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Recurring.anchorDate) private var items: [Recurring]
    @State private var toDelete: Recurring?

    private func title(_ r: Recurring) -> String {
        if !r.note.isEmpty { return r.note }
        return r.kind == .transfer ? "Transferencia" : (r.category?.name ?? "Sin categoría")
    }

    private func detail(_ r: Recurring) -> String {
        let times = r.count == 0 ? "sin fin" : "\(r.count) veces"
        var s = "\(r.frequency.label) · \(times) · desde \(Fmt.short.string(from: r.anchorDate))"
        if !r.active { s += " · detenida" }
        return s
    }

    var body: some View {
        List {
            ForEach(items) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title(r))
                        Text(detail(r)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(r.amount.money)
                        .bold()
                        .foregroundStyle(Theme.color(r.kind))
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { toDelete = r } label: {
                        Label("Eliminar", systemImage: "trash")
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        r.active.toggle()
                        try? context.save()
                        if r.active { materializeSeries(context) }
                    } label: {
                        Label(r.active ? "Detener" : "Reanudar",
                              systemImage: r.active ? "pause.fill" : "play.fill")
                    }
                    .tint(r.active ? Color.orange : Color.green)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("Sin series repetidas",
                                       systemImage: "repeat",
                                       description: Text("Activa «Repetido» al agregar un gasto o ingreso para programarlo."))
            }
        }
        .navigationTitle("Repetidos")
        .confirmationDialog(
            "¿Eliminar serie?",
            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar serie y sus pendientes", role: .destructive) {
                if let r = toDelete { deleteSeries(r) }
            }
            Button("Cancelar", role: .cancel) { toDelete = nil }
        } message: {
            Text("Los movimientos ya realizados se conservan.")
        }
    }

    private func deleteSeries(_ r: Recurring) {
        let uid = r.uid
        if !uid.isEmpty {
            let all = (try? context.fetch(FetchDescriptor<Movement>())) ?? []
            for m in all where m.seriesID == uid && !m.done {
                context.delete(m)
            }
        }
        context.delete(r)
        try? context.save()
        toDelete = nil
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
            HStack(spacing: 12) {
                IconBubble(icon: c.icon, color: Color(hex: c.colorHex), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).foregroundStyle(.primary)
                    if !c.subcategories.isEmpty {
                        Text(c.subcategories.sorted().joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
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
    @State private var subs: [String]
    @State private var newSub = ""

    private let icons = ["fork.knife", "cart.fill", "car.fill", "bus.fill", "house.fill", "cross.case.fill",
                         "gamecontroller.fill", "bag.fill", "bolt.fill", "book.fill", "gift.fill", "airplane",
                         "pawprint.fill", "tshirt.fill", "wifi", "phone.fill", "banknote.fill", "plus.circle.fill",
                         "creditcard.fill", "heart.fill", "cup.and.saucer.fill", "film.fill",
                         "wrench.and.screwdriver.fill", "ellipsis.circle.fill", "fuelpump.fill",
                         "dumbbell.fill", "ticket.fill", "building.columns.fill", "briefcase.fill",
                         "face.smiling.fill", "arrow.down.circle.fill", "tag.fill"]

    init(category: Category? = nil) {
        self.category = category
        _name = State(initialValue: category?.name ?? "")
        _icon = State(initialValue: category?.icon ?? "tag.fill")
        _colorHex = State(initialValue: category?.colorHex ?? appPalette[0])
        _isIncome = State(initialValue: category?.isIncome ?? false)
        _subs = State(initialValue: (category?.subcategories ?? []).sorted())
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

                Section("Subcategorías") {
                    ForEach(subs, id: \.self) { s in
                        Text(s)
                    }
                    .onDelete { idx in subs.remove(atOffsets: idx) }
                    HStack {
                        TextField("Nueva subcategoría", text: $newSub)
                            .onSubmit { addSub() }
                        Button("Agregar") { addSub() }
                            .disabled(newSub.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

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

    private func addSub() {
        let t = newSub.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if !subs.contains(t) { subs.append(t) }
        newSub = ""
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let c = category {
            c.name = n
            c.icon = icon
            c.colorHex = colorHex
            c.isIncome = isIncome
            c.subcategories = subs
        } else {
            let c = Category(name: n, icon: icon, colorHex: colorHex, isIncome: isIncome)
            c.subcategories = subs
            context.insert(c)
        }
        dismiss()
    }
}

// MARK: - Ajustar saldo a una fecha

struct AdjustBalanceView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Movement.date, order: .reverse) private var moves: [Movement]

    @State private var date = Date().startOfMonth
    @State private var targetText = "0"
    @State private var account: Account?
    @State private var message: String?

    private var included: [Account] { accounts.filter { $0.includeInTotal } }
    private var start: Date { Calendar.current.startOfDay(for: date) }

    private var balanceBefore: Double {
        included.reduce(0) { $0 + Calc.balance($1, moves, before: start) }
    }

    private var target: Double? {
        let t = targetText.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        return parseAmount(t)
    }

    private var diff: Double { round2((target ?? 0) - balanceBefore) }

    private var adjustments: [Movement] {
        moves.filter { $0.note == adjustmentNote && $0.category == nil && $0.ignored }
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Fecha", selection: $date, displayedComponents: .date)
                HStack {
                    Text("Saldo total en esa fecha")
                    Spacer()
                    TextField("0", text: $targetText)
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 140)
                }
                Picker("Cuenta del ajuste", selection: $account) {
                    Text("Elegir").tag(Account?.none)
                    ForEach(included) { a in Text(a.name).tag(Optional(a)) }
                }
            } footer: {
                Text("Se crea un movimiento «Ajuste de saldo» al inicio de ese día para que tu saldo total quede en el monto que elijas. No cuenta como ingreso ni gasto en tus reportes, y puedes borrarlo cuando quieras.")
            }

            Section("Vista previa") {
                LabeledContent("Saldo total antes de esa fecha", value: balanceBefore.money)
                LabeledContent("Ajuste que se creará") {
                    Text(diff.money).foregroundStyle(diff < 0 ? Theme.expense : Theme.income)
                }
                LabeledContent("Saldo total ese día", value: (target ?? 0).money)
            }

            Section {
                Button("Crear ajuste") { create() }
                    .bold()
                    .disabled(target == nil || account == nil || abs(diff) < 0.005)
            }

            if !adjustments.isEmpty {
                Section("Ajustes anteriores") {
                    ForEach(adjustments) { m in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.short.string(from: m.date))
                                Text(m.account?.name ?? "?").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text((m.kind == .expense ? -m.amount : m.amount).money)
                                .foregroundStyle(m.kind == .expense ? Theme.expense : Theme.income)
                        }
                    }
                    .onDelete { idx in
                        let list = adjustments
                        for i in idx { context.delete(list[i]) }
                        try? context.save()
                    }
                }
            }
        }
        .navigationTitle("Ajustar saldo")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if account == nil { account = included.first }
        }
        .alert("Listo",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func create() {
        guard let acc = account, let t = target else { return }
        let cal = Calendar.current
        // Un ajuste por día: se reemplaza el que ya exista en esa fecha.
        for m in adjustments where cal.isDate(m.date, inSameDayAs: start) {
            context.delete(m)
        }
        let d = diff
        let mv = Movement(amount: abs(d), kind: d > 0 ? .income : .expense, date: start,
                          note: adjustmentNote, account: acc, done: true, ignored: true,
                          observations: "Saldo total a \(t.money) el \(Fmt.short.string(from: start))")
        context.insert(mv)
        try? context.save()
        message = "Tu saldo total queda en \(t.money) al inicio del \(Fmt.short.string(from: start))."
    }
}
