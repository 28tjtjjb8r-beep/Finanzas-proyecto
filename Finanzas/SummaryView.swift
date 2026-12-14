import SwiftUI
import SwiftData
import Charts

struct CatTotal: Identifiable {
    let id: String
    let amount: Double
    let color: Color
    let icon: String
}

struct SummaryView: View {
    @Query private var accounts: [Account]
    @Query private var moves: [Movement]
    @State private var month = Date().startOfMonth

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

    private func shift(_ n: Int) {
        month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Saldo total")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(included.money)
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                    }
                    .padding(.vertical, 4)
                    if hasExcluded {
                        LabeledContent("Ahorros (fuera del saldo)", value: excluded.money)
                        LabeledContent("Patrimonio total", value: (included + excluded).money)
                    }
                }

                Section("Del mes") {
                    LabeledContent("Ingresos") { Text(income.money).foregroundStyle(.green) }
                    LabeledContent("Gastos") { Text(expense.money).foregroundStyle(.red) }
                    LabeledContent("Balance", value: (income - expense).money)
                }

                Section("Gastos por categoría") {
                    let t = totals
                    if t.isEmpty {
                        Text("Sin gastos este mes").foregroundStyle(.secondary)
                    } else {
                        Chart(t) { item in
                            SectorMark(angle: .value("Monto", item.amount),
                                       innerRadius: .ratio(0.6),
                                       angularInset: 1.5)
                                .foregroundStyle(item.color)
                        }
                        .frame(height: 200)
                        .padding(.vertical, 8)

                        ForEach(t) { item in
                            HStack {
                                Image(systemName: item.icon)
                                    .foregroundStyle(item.color)
                                    .frame(width: 28)
                                Text(item.id)
                                Spacer()
                                Text(item.amount.money)
                                Text(String(format: "%.0f%%", item.amount / expense * 100))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 16) {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(.headline)
                            .frame(minWidth: 140)
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    }
                }
            }
        }
    }
}
