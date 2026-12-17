import SwiftUI
import SwiftData

// MARK: - Indicador de estado

struct StatusBadge: View {
    let done: Bool

    var body: some View {
        if done {
            Image(systemName: "checkmark.circle.fill")
                .font(.body)
                .foregroundStyle(Theme.income)
        } else {
            ZStack {
                Circle().fill(Theme.expense)
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 18, height: 18)
        }
    }
}

// MARK: - Fila

struct MovementRow: View {
    let m: Movement
    var showStatus: Bool = true
    var showDate: Bool = false

    private var isTransfer: Bool { m.kind == .transfer }
    private var isAdjustment: Bool { m.note == adjustmentNote && m.category == nil }
    private var color: Color {
        if isAdjustment { return Color.gray }
        return isTransfer ? Theme.transfer : Color(hex: m.category?.colorHex ?? "#8E8E93")
    }
    private var icon: String {
        if isAdjustment { return "equal" }
        return isTransfer ? "arrow.left.arrow.right" : (m.category?.icon ?? "questionmark")
    }
    private var title: String {
        if !m.note.isEmpty { return m.note }
        return isTransfer ? "Transferencia" : (m.category?.name ?? "Sin categoría")
    }
    private var subtitle: String {
        var parts: [String] = []
        if showDate { parts.append(Fmt.dayShort.string(from: m.date)) }
        if isTransfer {
            parts.append("Transferencia")
            parts.append("\(m.account?.name ?? "?") → \(m.toAccount?.name ?? "?")")
        } else if isAdjustment {
            parts.append(m.account?.name ?? "?")
        } else {
            parts.append(categoryLabel(m.category, m.subcategory))
            parts.append(m.account?.name ?? "?")
        }
        parts.append(contentsOf: m.tagList)
        return parts.joined(separator: " | ")
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBubble(icon: icon, color: color, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                    if m.hasAttachment {
                        Image(systemName: "paperclip").font(.caption).foregroundStyle(.secondary)
                    }
                    if m.ignored {
                        Image(systemName: "eye.slash").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !m.observations.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                        Text(m.observations).lineLimit(2)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(m.amount.money)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.color(m.kind))
                if showStatus { StatusBadge(done: m.done) }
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
    @State private var searchAll = false
    @AppStorage("showDailyBalance") private var showDaily = false

    private var searchingAll: Bool { searchAll && !search.isEmpty }

    private var monthMoves: [Movement] {
        moves.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
    }

    private var filtered: [Movement] {
        let source = searchingAll ? moves : monthMoves
        return source.filter { m in
            if let k = kindFilter, m.kind != k { return false }
            if let a = accountFilter {
                let id = a.persistentModelID
                if m.account?.persistentModelID != id && m.toAccount?.persistentModelID != id { return false }
            }
            if !search.isEmpty {
                let hay = m.note + " " + (m.category?.name ?? "") + " " + m.subcategory + " "
                    + (m.account?.name ?? "") + " " + m.tags + " " + m.observations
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

    /// Saldo al final de cada día (cuentas incluidas en el total, o la cuenta filtrada).
    private func dailyBalances(_ days: [Date]) -> [Date: Double] {
        let accs: [Account] = accountFilter.map { [$0] } ?? accounts.filter { $0.includeInTotal }
        let ids = Set(accs.map { $0.persistentModelID })
        var running = accs.reduce(0) { $0 + $1.initialBalance }
        var effects: [(Date, Double)] = []
        for m in moves where m.done {
            let from = m.account.map { ids.contains($0.persistentModelID) } ?? false
            let to = m.toAccount.map { ids.contains($0.persistentModelID) } ?? false
            var d = 0.0
            switch m.kind {
            case .income: if from { d += m.amount }
            case .expense: if from { d -= m.amount }
            case .transfer:
                if from { d -= m.amount }
                if to { d += m.amount }
            }
            if d != 0 { effects.append((m.date, d)) }
        }
        effects.sort { $0.0 < $1.0 }
        let cal = Calendar.current
        var result: [Date: Double] = [:]
        var i = 0
        for day in days.sorted() {
            let end = cal.date(byAdding: .day, value: 1, to: day) ?? day
            while i < effects.count && effects[i].0 < end {
                running += effects[i].1
                i += 1
            }
            result[day] = running
        }
        return result
    }

    private var currentBalance: Double {
        accounts.filter { $0.includeInTotal }.reduce(0) { $0 + Calc.balance($1, moves) }
    }

    private var monthBalance: Double {
        monthMoves.filter { $0.countsInStats }.reduce(0) { acc, m in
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
            Toggle("Balance diario", isOn: $showDaily)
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
            Button { searchAll.toggle() } label: {
                Text(searchAll ? "Todo" : "Mes")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(searchAll ? Color.white : Theme.purple)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(searchAll ? Theme.purple : Theme.purple.opacity(0.12)))
            }
            .buttonStyle(.plain)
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

    private func rowView(_ m: Movement) -> some View {
        MovementRow(m: m)
            .onTapGesture { editing = m }
            .swipeActions(edge: .leading) {
                Button {
                    m.done.toggle()
                    try? context.save()
                } label: {
                    Label(m.done ? "Pendiente" : "Realizado",
                          systemImage: m.done ? "pin.fill" : "checkmark")
                }
                .tint(m.done ? Color.orange : Color.green)
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { context.delete(m) } label: {
                    Label("Eliminar", systemImage: "trash")
                }
            }
            .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func dayHeader(_ day: Date, _ balance: Double?) -> some View {
        HStack {
            Text(dayTitle(day, withMonth: searchingAll))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            if let b = balance {
                Text("Saldo " + b.money)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(b < 0 ? Theme.expense : Color.secondary)
            }
        }
        .textCase(nil)
        .padding(.horizontal, 4)
    }

    private var list: some View {
        let g = groups
        let balances: [Date: Double] = showDaily ? dailyBalances(g.map { $0.day }) : [:]
        return List {
            ForEach(g) { group in
                Section {
                    ForEach(group.items) { m in
                        rowView(m)
                    }
                } header: {
                    dayHeader(group.day, balances[group.day])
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
