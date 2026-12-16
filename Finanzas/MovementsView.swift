import SwiftUI
import SwiftData

// MARK: - Fila

struct MovementRow: View {
    let m: Movement

    private var isTransfer: Bool { m.kind == .transfer }
    private var color: Color {
        isTransfer ? Theme.transfer : Color(hex: m.category?.colorHex ?? "#8E8E93")
    }
    private var icon: String {
        isTransfer ? "arrow.left.arrow.right" : (m.category?.icon ?? "questionmark")
    }
    private var title: String {
        if !m.note.isEmpty { return m.note }
        return isTransfer ? "Transferencia" : (m.category?.name ?? "Sin categoría")
    }
    private var subtitle: String {
        if isTransfer {
            return "Transferencia | \(m.account?.name ?? "?") → \(m.toAccount?.name ?? "?")"
        }
        var cat = m.category?.name ?? "Sin categoría"
        if !m.subcategory.isEmpty { cat += " › " + m.subcategory }
        return "\(cat) | \(m.account?.name ?? "?")"
    }
    private var amountColor: Color { Theme.color(m.kind) }

    var body: some View {
        HStack(spacing: 14) {
            IconBubble(icon: icon, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body).lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(m.amount.money)
                    .font(.body.weight(.medium))
                    .foregroundStyle(amountColor)
                Image(systemName: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.income)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Lista de transacciones

struct DayGroup: Identifiable {
    let day: Date
    let items: [Movement]
    var id: Date { day }
}

struct MovementsView: View {
    @Binding var month: Date
    @Environment(\.modelContext) private var context
    @Query(sort: \Movement.date, order: .reverse) private var moves: [Movement]
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @State private var search = ""
    @State private var kindFilter: TxKind?
    @State private var accountFilter: Account?
    @State private var editing: Movement?

    private var monthMoves: [Movement] {
        moves.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
    }

    private var filtered: [Movement] {
        monthMoves.filter { m in
            if let k = kindFilter, m.kind != k { return false }
            if let a = accountFilter {
                let id = a.persistentModelID
                if m.account?.persistentModelID != id && m.toAccount?.persistentModelID != id { return false }
            }
            if !search.isEmpty {
                let hay = m.note + " " + (m.category?.name ?? "") + " " + m.subcategory + " " + (m.account?.name ?? "")
                if !hay.localizedCaseInsensitiveContains(search) { return false }
            }
            return true
        }
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { day in
            DayGroup(day: day, items: (dict[day] ?? []).sorted { $0.date > $1.date })
        }
    }

    private var currentBalance: Double {
        accounts.filter { $0.includeInTotal }.reduce(0) { $0 + Calc.balance($1, moves) }
    }
    private var monthBalance: Double {
        monthMoves.reduce(0) { acc, m in
            switch m.kind {
            case .income: return acc + m.amount
            case .expense: return acc - m.amount
            case .transfer: return acc
            }
        }
    }

    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.purple) {
                MonthNavigator(month: $month)
            } content: {
                VStack(spacing: 0) {
                    summaryRow
                    searchBar
                    list
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { kindMenu }
                ToolbarItem(placement: .topBarTrailing) { accountMenu }
            }
            .fullScreenCover(item: $editing) { MovementForm(movement: $0) }
        }
    }

    // Cabecera

    private var kindMenu: some View {
        Menu {
            Picker("Tipo", selection: $kindFilter) {
                Text("Transacciones").tag(TxKind?.none)
                ForEach(TxKind.allCases, id: \.self) { k in
                    Text(k.label + "s").tag(Optional(k))
                }
            }
        } label: {
            HeaderPill(text: kindFilter.map { $0.label + "s" } ?? "Transacciones")
        }
    }

    private var accountMenu: some View {
        Menu {
            Picker("Cuenta", selection: $accountFilter) {
                Text("Todas las cuentas").tag(Account?.none)
                ForEach(accounts) { a in
                    Text(a.name).tag(Optional(a))
                }
            }
        } label: {
            Image(systemName: accountFilter == nil ? "ellipsis" : "line.3.horizontal.decrease")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.28)))
        }
    }

    // Hoja blanca

    private func summaryItem(_ icon: String, _ title: String, _ value: Double) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value.money)
                    .font(.headline)
                    .foregroundStyle(value < 0 ? Theme.expense : Theme.income)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private var summaryRow: some View {
        HStack(spacing: 12) {
            summaryItem("lock", "Saldo actual", currentBalance)
            Divider().frame(height: 40)
            summaryItem("wallet.pass", "Balance mensual", monthBalance)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
            TextField("Buscar", text: $search)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 2)
        )
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var list: some View {
        let g = groups
        return List {
            ForEach(g) { group in
                Section {
                    ForEach(group.items) { m in
                        MovementRow(m: m)
                            .onTapGesture { editing = m }
                            .swipeActions {
                                Button(role: .destructive) { context.delete(m) } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                } header: {
                    Text(dayTitle(group.day))
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .textCase(nil)
                        .padding(.leading, 4)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if g.isEmpty {
                ContentUnavailableView("Sin movimientos",
                                       systemImage: "tray",
                                       description: Text("No hay nada en este mes. Toca + para registrar uno."))
            }
        }
    }
}

// MARK: - Formulario (nuevo / editar)

struct MovementForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currencyCode") private var currencyCode = "MXN"
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Category.name) private var categories: [Category]
    @FocusState private var amountFocused: Bool

    var movement: Movement?
    @State private var kind: TxKind
    @State private var amountText: String
    @State private var date: Date
    @State private var customDate: Bool
    @State private var note: String
    @State private var subcategory: String
    @State private var account: Account?
    @State private var toAccount: Account?
    @State private var category: Category?

    init(movement: Movement? = nil) {
        self.movement = movement
        let cal = Calendar.current
        _kind = State(initialValue: movement?.kind ?? .expense)
        _amountText = State(initialValue: movement.map { plainAmount($0.amount) } ?? "")
        _date = State(initialValue: movement?.date ?? Date())
        _customDate = State(initialValue: movement.map { !(cal.isDateInToday($0.date) || cal.isDateInYesterday($0.date)) } ?? false)
        _note = State(initialValue: movement?.note ?? "")
        _subcategory = State(initialValue: movement?.subcategory ?? "")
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

    private var valueLabel: String {
        switch kind {
        case .expense: return "Valor del gasto"
        case .income: return "Valor del ingreso"
        case .transfer: return "Valor de la transferencia"
        }
    }

    private var currencySymbol: String {
        let s = Double(0).formatted(.currency(code: currencyCode))
        return s.filter { !$0.isNumber && $0 != "." && $0 != "," && !$0.isWhitespace }
    }

    private var filteredCategories: [Category] {
        categories.filter { $0.isIncome == (kind == .income) }
    }

    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.color(kind)) {
                header
            } content: {
                formRows
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Text("Cancelar")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(Capsule().fill(Color.white.opacity(0.28)))
                        }
                        Menu {
                            ForEach(TxKind.allCases, id: \.self) { k in
                                Button(k.label) { kind = k }
                            }
                        } label: {
                            HeaderPill(text: kind.label)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { saveButton }
            .onAppear {
                if account == nil {
                    account = accounts.first(where: { $0.includeInTotal }) ?? accounts.first
                }
            }
            .task {
                if movement == nil {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    amountFocused = true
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

    // Cabecera con el monto

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(valueLabel)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(currencySymbol)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                TextField("", text: $amountText,
                          prompt: Text("0.00").foregroundStyle(.white.opacity(0.55)))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                Text(currencyCode)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Filas del formulario

    private func row<C: View>(_ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(.primary)
            content()
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .background(Capsule().fill(selected ? Theme.dark(kind) : Color(.systemGray6)))
        }
        .buttonStyle(.plain)
    }

    private func selectionChip(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).foregroundStyle(.primary)
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .overlay(Capsule().stroke(color, lineWidth: 1.5))
    }

    private var dateRow: some View {
        row("calendar") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    chip("Hoy", selected: !customDate && Calendar.current.isDateInToday(date)) {
                        date = Date()
                        customDate = false
                    }
                    chip("Ayer", selected: !customDate && Calendar.current.isDateInYesterday(date)) {
                        date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                        customDate = false
                    }
                    chip("Otros", selected: customDate) { customDate = true }
                    Spacer(minLength: 0)
                }
                if customDate {
                    DatePicker("", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var noteRow: some View {
        row("pencil") {
            TextField("Descripción", text: $note)
        }
    }

    private var categoryRow: some View {
        row("bookmark") {
            Menu {
                Button("Sin categoría") { category = nil }
                ForEach(filteredCategories) { c in
                    Button { category = c } label: { Label(c.name, systemImage: c.icon) }
                }
            } label: {
                HStack {
                    selectionChip(icon: category?.icon ?? "questionmark.circle",
                                  text: category?.name ?? "Sin categoría",
                                  color: category.map { Color(hex: $0.colorHex) } ?? Color.gray)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var subcategoryRow: some View {
        row("arrow.turn.down.right") {
            TextField("Subcategoría (opcional)", text: $subcategory)
        }
    }

    private func accountRow(_ icon: String, _ label: String?, _ selection: Binding<Account?>) -> some View {
        row(icon) {
            Menu {
                ForEach(accounts) { a in
                    Button { selection.wrappedValue = a } label: { Text(a.name) }
                }
            } label: {
                HStack {
                    if let label = label {
                        Text(label)
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .leading)
                    }
                    selectionChip(icon: "creditcard.fill",
                                  text: selection.wrappedValue?.name ?? "Elegir cuenta",
                                  color: selection.wrappedValue.map { Color(hex: $0.colorHex) } ?? Color.gray)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var formRows: some View {
        ScrollView {
            VStack(spacing: 0) {
                dateRow
                noteRow
                if kind == .transfer {
                    accountRow("arrow.up.right.circle", "Desde", $account)
                    accountRow("arrow.down.left.circle", "Hacia", $toAccount)
                } else {
                    categoryRow
                    subcategoryRow
                    accountRow("creditcard", nil, $account)
                }

                if let m = movement {
                    Button(role: .destructive) {
                        context.delete(m)
                        dismiss()
                    } label: {
                        Label("Eliminar movimiento", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var saveButton: some View {
        Button { save() } label: {
            Text("Guardar")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(Theme.dark(kind)))
        }
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.5)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private func save() {
        guard let amt = amount, let acc = account else { return }
        let sub = subcategory.trimmingCharacters(in: .whitespaces)
        if let m = movement {
            m.amount = amt
            m.kind = kind
            m.date = date
            m.note = note
            m.account = acc
            m.toAccount = kind == .transfer ? toAccount : nil
            m.category = kind == .transfer ? nil : category
            m.subcategory = kind == .transfer ? "" : sub
        } else {
            context.insert(Movement(amount: amt, kind: kind, date: date, note: note,
                                    account: acc,
                                    toAccount: kind == .transfer ? toAccount : nil,
                                    category: kind == .transfer ? nil : category,
                                    subcategory: kind == .transfer ? "" : sub))
        }
        dismiss()
    }
}
