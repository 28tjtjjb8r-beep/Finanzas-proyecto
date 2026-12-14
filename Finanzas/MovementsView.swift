import SwiftUI
import SwiftData

struct MovementRow: View {
    let m: Movement

    private var isTransfer: Bool { m.kind == .transfer }
    private var color: Color {
        isTransfer ? .blue : Color(hex: m.category?.colorHex ?? "#8E8E93")
    }
    private var icon: String {
        isTransfer ? "arrow.left.arrow.right" : (m.category?.icon ?? "questionmark.circle")
    }
    private var title: String {
        if !m.note.isEmpty { return m.note }
        return isTransfer ? "Transferencia" : (m.category?.name ?? "Sin categoría")
    }
    private var subtitle: String {
        let date = m.date.formatted(date: .abbreviated, time: .omitted)
        if isTransfer {
            return "\(m.account?.name ?? "?") → \(m.toAccount?.name ?? "?") · \(date)"
        }
        return "\(m.category?.name ?? "Sin categoría") · \(m.account?.name ?? "?") · \(date)"
    }
    private var amountText: String {
        switch m.kind {
        case .expense: return "-" + m.amount.money
        case .income: return "+" + m.amount.money
        case .transfer: return m.amount.money
        }
    }
    private var amountColor: Color {
        switch m.kind {
        case .expense: return .red
        case .income: return .green
        case .transfer: return .blue
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(color.opacity(0.18)).frame(width: 38, height: 38)
                Image(systemName: icon).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(amountText).bold().foregroundStyle(amountColor)
        }
    }
}

struct MovementsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Movement.date, order: .reverse) private var moves: [Movement]
    @State private var search = ""
    @State private var showNew = false
    @State private var editing: Movement?

    private var filtered: [Movement] {
        guard !search.isEmpty else { return moves }
        return moves.filter {
            ($0.note + " " + ($0.category?.name ?? "") + " " + ($0.account?.name ?? ""))
                .localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { m in
                    Button { editing = m } label: { MovementRow(m: m) }
                        .buttonStyle(.plain)
                }
                .onDelete { idx in
                    let items = filtered
                    for i in idx { context.delete(items[i]) }
                }
            }
            .overlay {
                if moves.isEmpty {
                    ContentUnavailableView("Sin movimientos",
                                           systemImage: "tray",
                                           description: Text("Toca + para registrar el primero."))
                }
            }
            .searchable(text: $search, prompt: "Buscar")
            .navigationTitle("Movimientos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showNew) { MovementForm() }
            .sheet(item: $editing) { MovementForm(movement: $0) }
        }
    }
}

struct MovementForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.name) private var categories: [Category]

    var movement: Movement?
    @State private var kind: TxKind
    @State private var amountText: String
    @State private var date: Date
    @State private var note: String
    @State private var account: Account?
    @State private var toAccount: Account?
    @State private var category: Category?

    init(movement: Movement? = nil) {
        self.movement = movement
        _kind = State(initialValue: movement?.kind ?? .expense)
        _amountText = State(initialValue: movement.map { String($0.amount) } ?? "")
        _date = State(initialValue: movement?.date ?? Date())
        _note = State(initialValue: movement?.note ?? "")
        _account = State(initialValue: movement?.account)
        _toAccount = State(initialValue: movement?.toAccount)
        _category = State(initialValue: movement?.category)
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
                    DatePicker("Fecha", selection: $date, displayedComponents: .date)
                    TextField("Nota (opcional)", text: $note)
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
            }
            .navigationTitle(movement == nil ? "Nuevo movimiento" : "Editar movimiento")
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
        if let m = movement {
            m.amount = amt
            m.kind = kind
            m.date = date
            m.note = note
            m.account = acc
            m.toAccount = kind == .transfer ? toAccount : nil
            m.category = kind == .transfer ? nil : category
        } else {
            context.insert(Movement(amount: amt, kind: kind, date: date, note: note,
                                    account: acc,
                                    toAccount: kind == .transfer ? toAccount : nil,
                                    category: kind == .transfer ? nil : category))
        }
        dismiss()
    }
}
