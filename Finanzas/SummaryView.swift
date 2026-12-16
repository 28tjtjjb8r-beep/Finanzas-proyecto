import SwiftUI
import SwiftData
import Charts

struct CatTotal: Identifiable {
    let id: String
    let amount: Double
    let color: Color
    let icon: String
}

struct HomeView: View {
    @Binding var month: Date
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var moves: [Movement]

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
        monthMoves.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount }
    }
    private var expense: Double {
        monthMoves.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
    }

    private var totals: [CatTotal] {
        var dict: [String: (Double, Color, String)] = [:]
        for m in monthMoves where m.kind == .expense {
            let name = m.category?.name ?? "Sin categoría"
            let cur = dict[name] ?? (0,
                                     Color(hex: m.category?.colorHex ?? "#8E8E93"),
                                     m.category?.icon ?? "questionmark.circle")
            dict[name] = (cur.0 + m.amount, cur.1, cur.2)
        }
        return dict
            .map { CatTotal(id: $0.key, amount: $0.value.0, color: $0.value.1, icon: $0.value.2) }
            .sorted { $0.amount > $1.amount }
    }

    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.purple) {
                header
            } content: {
                ScrollView {
                    VStack(spacing: 18) {
                        HStack(spacing: 12) {
                            statCard("Ingresos", income, Theme.income, "arrow.down")
                            statCard("Gastos", expense, Theme.expense, "arrow.up")
                        }
                        categoriesCard
                        accountsCard
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Principal")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            MonthNavigator(month: $month)
            VStack(spacing: 4) {
                Text("Saldo total")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                Text(included.money)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                if hasExcluded {
                    Text("Ahorros fuera del saldo: \(excluded.money)")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
    }

    private func statCard(_ title: String, _ value: Double, _ color: Color, _ icon: String) -> some View {
        HStack(spacing: 10) {
            IconBubble(icon: icon, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value.money)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var categoriesCard: some View {
        let t = totals
        return VStack(alignment: .leading, spacing: 12) {
            Text("Gastos por categoría").font(.headline)
            if t.isEmpty {
                Text("Sin gastos este mes").foregroundStyle(.secondary)
            } else {
                Chart(t) { item in
                    SectorMark(angle: .value("Monto", item.amount),
                               innerRadius: .ratio(0.62),
                               angularInset: 1.5)
                        .foregroundStyle(item.color)
                }
                .frame(height: 200)

                ForEach(t) { item in
                    HStack(spacing: 12) {
                        IconBubble(icon: item.icon, color: item.color, size: 34)
                        Text(item.id)
                        Spacer()
                        Text(item.amount.money)
                        Text(String(format: "%.0f%%", item.amount / expense * 100))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .font(.subheadline)
                }
            }
        }
        .card()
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
                    Text(Calc.balance(a, moves).money)
                }
                .font(.subheadline)
            }
        }
        .card()
    }
}
