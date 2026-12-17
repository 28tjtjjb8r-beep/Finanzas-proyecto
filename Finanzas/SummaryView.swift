import SwiftUI
import SwiftData
import Charts

struct CatTotal: Identifiable, Hashable {
    let id: String
    let catID: PersistentIdentifier?
    let amount: Double
    let colorHex: String
    let icon: String

    var color: Color { Color(hex: colorHex) }
}

// MARK: - Principal

struct HomeView: View {
    @Binding var month: Date
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var moves: [Movement]
    @AppStorage("hideAmounts") private var hideAmounts = false
    @State private var detail: CatTotal?
    @State private var selectedAngle: Double?

    private var included: Double {
        accounts.filter { $0.includeInTotal }.reduce(0) { $0 + Calc.balance($1, moves) }
    }
    private var excluded: Double {
        accounts.filter { !$0.includeInTotal }.reduce(0) { $0 + Calc.balance($1, moves) }
    }
    private var hasExcluded: Bool { accounts.contains { !$0.includeInTotal } }

    private var monthMoves: [Movement] {
        moves.filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
    }
    private var income: Double {
        monthMoves.filter { $0.kind == .income && $0.countsInStats }.reduce(0) { $0 + $1.amount }
    }
    private var expense: Double {
        monthMoves.filter { $0.kind == .expense && $0.countsInStats }.reduce(0) { $0 + $1.amount }
    }

    private func pending(_ k: TxKind) -> [Movement] {
        monthMoves.filter { !$0.done && $0.kind == k }
    }

    private var totals: [CatTotal] {
        var dict: [String: (Double, PersistentIdentifier?, String, String)] = [:]
        for m in monthMoves where m.kind == .expense && m.countsInStats {
            let name = m.category?.name ?? "Sin categoría"
            let cur = dict[name] ?? (0, m.category?.persistentModelID,
                                     m.category?.colorHex ?? "#8E8E93",
                                     m.category?.icon ?? "questionmark")
            dict[name] = (cur.0 + m.amount, cur.1, cur.2, cur.3)
        }
        return dict
            .map { CatTotal(id: $0.key, catID: $0.value.1, amount: $0.value.0,
                            colorHex: $0.value.2, icon: $0.value.3) }
            .sorted { $0.amount > $1.amount }
    }

    private var monthOptions: [Date] {
        let cal = Calendar.current
        let base = Date().startOfMonth
        return (-24...6).reversed().compactMap { cal.date(byAdding: .month, value: $0, to: base) }
    }

    private func shown(_ v: Double) -> String {
        hideAmounts ? "• • • • •" : v.money
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                Color(.secondarySystemGroupedBackground)
                    .frame(height: 0)
                    .ignoresSafeArea(edges: .top)
                ScrollView {
                    VStack(spacing: 22) {
                        topCard
                        pendingSection
                        categoriesCard.padding(.horizontal, 16)
                        accountsCard.padding(.horizontal, 16)
                    }
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detail) { item in
                CategoryDetailView(item: item, month: month)
            }
        }
    }

    // Tarjeta superior

    private var monthMenu: some View {
        Menu {
            ForEach(monthOptions, id: \.self) { m in
                Button(monthTitle(m)) { month = m }
            }
        } label: {
            HStack(spacing: 8) {
                Text(monthTitle(month)).font(.title2)
                Image(systemName: "chevron.down").font(.headline.weight(.regular))
            }
            .foregroundStyle(.secondary)
        }
    }

    private func flowItem(_ title: String, _ value: Double, _ color: Color, _ icon: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(color)
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(shown(value))
                    .font(.headline)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var topCard: some View {
        VStack(spacing: 16) {
            monthMenu
            VStack(spacing: 6) {
                Text("Saldo actual en cuentas")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(shown(included))
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if hasExcluded && !hideAmounts {
                    Text("Ahorros fuera del saldo: \(excluded.money)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button { hideAmounts.toggle() } label: {
                    Image(systemName: hideAmounts ? "eye.slash" : "eye")
                        .font(.title3)
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 36)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 12) {
                flowItem("Ingresos", income, Theme.income, "arrow.up")
                flowItem("Gastos", expense, Theme.expense, "arrow.down")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background(
            UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        )
    }

    // Pendientes

    private func pendingTile(_ k: TxKind, _ title: String, _ icon: String) -> some View {
        let items = pending(k)
        let total = items.reduce(0) { $0 + $1.amount }
        return NavigationLink {
            PendingListView(kind: k, month: month)
        } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.primary)
                    Spacer()
                    if !items.isEmpty {
                        Text("\(items.count)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(minWidth: 30, minHeight: 30)
                            .background(Circle().fill(Theme.color(k)))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(shown(total))
                        .font(.headline)
                        .foregroundStyle(Theme.color(k))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private struct PendingKind: Identifiable {
        let kind: TxKind
        let title: String
        let icon: String
        var id: String { kind.rawValue }
    }

    private var pendingKinds: [PendingKind] {
        let all = [
            PendingKind(kind: .expense, title: "Gastos pendientes", icon: "arrow.down.to.line"),
            PendingKind(kind: .income, title: "Ingresos pendientes", icon: "arrow.up.to.line"),
            PendingKind(kind: .transfer, title: "Transferencias pendientes", icon: "arrow.left.arrow.right")
        ]
        return all.filter { !pending($0.kind).isEmpty }
    }

    @ViewBuilder
    private var pendingSection: some View {
        let kinds = pendingKinds
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pendientes y Alertas")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(kinds) { k in
                            pendingTile(k.kind, k.title, k.icon)
                                .frame(width: 172)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // Gastos por categoría

    private func category(at angle: Double, in t: [CatTotal]) -> CatTotal? {
        var acc = 0.0
        for item in t {
            acc += item.amount
            if angle <= acc { return item }
        }
        return t.last
    }

    private func percent(_ v: Double) -> String {
        guard expense > 0 else { return "0%" }
        return String(format: "%.0f%%", v / expense * 100)
    }

    private func chart(_ t: [CatTotal]) -> some View {
        Chart(t) { item in
            SectorMark(angle: .value("Monto", item.amount),
                       innerRadius: .ratio(0.55),
                       angularInset: 1.5)
                .foregroundStyle(item.color)
                .annotation(position: .overlay) {
                    if expense > 0 && item.amount / expense >= 0.05 {
                        Text(percent(item.amount))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                    }
                }
        }
        .chartAngleSelection(value: $selectedAngle)
        .chartBackground { _ in
            VStack(spacing: 2) {
                Text("Total").font(.caption).foregroundStyle(.secondary)
                Text(shown(expense)).font(.subheadline.weight(.semibold))
            }
        }
        .frame(height: 220)
        .onChange(of: selectedAngle) { _, angle in
            guard let a = angle else { return }
            detail = category(at: a, in: t)
            selectedAngle = nil
        }
    }

    private var categoriesCard: some View {
        let t = totals
        return VStack(alignment: .leading, spacing: 12) {
            Text("Gastos por categoría").font(.headline)
            if t.isEmpty {
                Text("Sin gastos este mes").foregroundStyle(.secondary)
            } else {
                chart(t)
                ForEach(t) { item in
                    Button { detail = item } label: {
                        HStack(spacing: 12) {
                            IconBubble(icon: item.icon, color: item.color, size: 32)
                            Text(item.id).foregroundStyle(.primary)
                            Spacer()
                            Text(shown(item.amount)).foregroundStyle(.primary)
                            Text(percent(item.amount))
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .font(.subheadline)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .whiteCard()
    }

    private var accountsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cuentas").font(.headline)
                Spacer()
                NavigationLink("Administrar") { AccountsView() }
                    .font(.subheadline)
                    .tint(Theme.purple)
            }
            ForEach(accounts.filter { $0.showInList }) { a in
                HStack(spacing: 12) {
                    Circle().fill(Color(hex: a.colorHex)).frame(width: 12, height: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.name)
                        if !a.includeInTotal {
                            Text("Fuera del saldo total")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(shown(Calc.balance(a, moves)))
                }
                .font(.subheadline)
            }
        }
        .whiteCard()
    }
}

// MARK: - Lista de pendientes

struct PendingListView: View {
    let kind: TxKind
    let month: Date
    @Environment(\.modelContext) private var context
    @Query(sort: \Movement.date) private var moves: [Movement]
    @State private var editing: Movement?

    private var items: [Movement] {
        moves.filter {
            !$0.done && $0.kind == kind
                && Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month)
        }
    }

    private var title: String {
        switch kind {
        case .expense: return "Gastos pendientes"
        case .income: return "Ingresos pendientes"
        case .transfer: return "Transferencias pendientes"
        }
    }

    var body: some View {
        let list = items
        return List {
            Section {
                LabeledContent("Total") {
                    Text(list.reduce(0) { $0 + $1.amount }.money)
                        .font(.headline)
                        .foregroundStyle(Theme.color(kind))
                }
                LabeledContent("Movimientos", value: "\(list.count)")
            }
            Section {
                ForEach(list) { m in
                    HStack(spacing: 10) {
                        MovementRow(m: m, showStatus: false, showDate: true)
                            .onTapGesture { editing = m }
                        Button {
                            withAnimation {
                                m.done = true
                                try? context.save()
                            }
                        } label: {
                            Image(systemName: "checkmark.circle")
                                .font(.title2)
                                .foregroundStyle(Theme.income)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } footer: {
                if !list.isEmpty {
                    Text("Toca el check cuando ya haya sucedido.")
                }
            }
        }
        .overlay {
            if list.isEmpty {
                ContentUnavailableView("Nada pendiente",
                                       systemImage: "checkmark.circle",
                                       description: Text("No hay pendientes de este tipo en \(monthTitle(month))."))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $editing) { MovementForm(movement: $0) }
    }
}

// MARK: - Desglose de una categoría

struct CategoryDetailView: View {
    let item: CatTotal
    let month: Date
    @Query(sort: \Movement.date, order: .reverse) private var moves: [Movement]
    @State private var editing: Movement?

    private var items: [Movement] {
        moves.filter {
            $0.kind == .expense && $0.countsInStats
                && $0.category?.persistentModelID == item.catID
                && Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month)
        }
    }

    private func subTotals(_ list: [Movement]) -> [(name: String, total: Double)] {
        var dict: [String: Double] = [:]
        for m in list {
            let key = m.subcategory.isEmpty ? "Sin subcategoría" : m.subcategory
            dict[key, default: 0] += m.amount
        }
        return dict.map { (name: $0.key, total: $0.value) }.sorted { $0.total > $1.total }
    }

    var body: some View {
        let list = items
        let total = list.reduce(0) { $0 + $1.amount }
        let subs = subTotals(list)
        let hasSubs = list.contains { !$0.subcategory.isEmpty }
        return List {
            Section {
                HStack(spacing: 14) {
                    IconBubble(icon: item.icon, color: item.color, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(total.money).font(.title3.weight(.semibold))
                        Text("\(list.count) movimientos en \(monthTitle(month))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if hasSubs {
                Section("Subcategorías") {
                    ForEach(subs, id: \.name) { s in
                        HStack {
                            Text(s.name)
                            Spacer()
                            Text(s.total.money)
                            Text(total > 0 ? String(format: "%.0f%%", s.total / total * 100) : "")
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                        }
                        .font(.subheadline)
                    }
                }
            }
            Section("Movimientos") {
                ForEach(list) { m in
                    MovementRow(m: m, showDate: true)
                        .onTapGesture { editing = m }
                }
            }
        }
        .navigationTitle(item.id)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $editing) { MovementForm(movement: $0) }
    }
}
