import SwiftUI
import SwiftData

struct BudgetsView: View {
    @Binding var month: Date
    @Environment(\.modelContext) private var context
    @Query private var budgets: [Budget]
    @Query private var moves: [Movement]
    @State private var showNew = false
    @State private var editing: Budget?

    private func spent(_ b: Budget) -> Double {
        guard let cid = b.category?.persistentModelID else { return 0 }
        return moves
            .filter {
                $0.kind == .expense
                && $0.countsInStats
                && $0.category?.persistentModelID == cid
                && Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month)
            }
            .reduce(0) { $0 + $1.amount }
    }

    private var totalLimit: Double { budgets.reduce(0) { $0 + $1.limit } }
    private var totalSpent: Double { budgets.reduce(0) { $0 + spent($1) } }

    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.purple) {
                header
            } content: {
                ZStack {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(budgets) { b in card(b) }
                        }
                        .padding(20)
                    }
                    if budgets.isEmpty {
                        ContentUnavailableView("Sin presupuestos",
                                               systemImage: "flag",
                                               description: Text("Toca + para fijar un límite mensual por categoría."))
                    }
                }
            }
            .navigationTitle("Presupuestos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: {
                        Image(systemName: "plus")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.28)))
                    }
                }
            }
            .sheet(isPresented: $showNew) { BudgetForm() }
            .sheet(item: $editing) { BudgetForm(budget: $0) }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            MonthNavigator(month: $month)
            VStack(spacing: 4) {
                Text("Gastado de lo presupuestado")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                Text("\(totalSpent.money) / \(totalLimit.money)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
    }

    private func card(_ b: Budget) -> some View {
        let s = spent(b)
        let ratio = b.limit > 0 ? s / b.limit : 0
        let tint: Color = ratio > 1 ? Theme.expense : (ratio > 0.8 ? .orange : Theme.income)
        let color = Color(hex: b.category?.colorHex ?? "#8E8E93")
        return Button { editing = b } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    IconBubble(icon: b.category?.icon ?? "questionmark", color: color, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.category?.name ?? "Sin categoría").foregroundStyle(.primary)
                        Text("\(s.money) de \(b.limit.money)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(String(format: "%.0f%%", ratio * 100))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemGray5))
                        Capsule().fill(tint).frame(width: g.size.width * min(ratio, 1))
                    }
                }
                .frame(height: 8)
                Text(b.limit - s >= 0
                     ? "Quedan \((b.limit - s).money)"
                     : "Excedido por \((s - b.limit).money)")
                    .font(.caption)
                    .foregroundStyle(b.limit - s >= 0 ? Color.secondary : Theme.expense)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}

struct BudgetForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var budget: Budget?
    @State private var category: Category?
    @State private var dummySub = ""
    @State private var limitText: String
    @State private var showPicker = false

    init(budget: Budget? = nil) {
        self.budget = budget
        _category = State(initialValue: budget?.category)
        _limitText = State(initialValue: budget.map { plainAmount($0.limit) } ?? "")
    }

    private var limit: Double? {
        guard let v = parseAmount(limitText), v > 0 else { return nil }
        return v
    }

    var body: some View {
        NavigationStack {
            Form {
                Button { showPicker = true } label: {
                    HStack(spacing: 12) {
                        if let c = category {
                            IconBubble(icon: c.icon, color: Color(hex: c.colorHex), size: 34)
                            Text(c.name).foregroundStyle(.primary)
                        } else {
                            Text("Elegir categoría").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                TextField("Límite mensual", text: $limitText).keyboardType(.decimalPad)

                if let b = budget {
                    Button("Eliminar presupuesto", role: .destructive) {
                        context.delete(b)
                        dismiss()
                    }
                }
            }
            .navigationTitle(budget == nil ? "Nuevo presupuesto" : "Editar presupuesto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }.disabled(limit == nil || category == nil)
                }
            }
            .sheet(isPresented: $showPicker) {
                CategoryPickerSheet(isIncome: false, allowSub: false,
                                    category: $category, subcategory: $dummySub)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func save() {
        guard let l = limit else { return }
        if let b = budget {
            b.category = category
            b.limit = l
        } else {
            context.insert(Budget(category: category, limit: l))
        }
        dismiss()
    }
}
