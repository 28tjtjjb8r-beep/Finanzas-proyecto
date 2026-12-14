import SwiftUI
import SwiftData

struct BudgetsView: View {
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
                && $0.category?.persistentModelID == cid
                && Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month)
            }
            .reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(budgets) { b in
                    let s = spent(b)
                    let ratio = b.limit > 0 ? s / b.limit : 0
                    Button { editing = b } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(b.category?.name ?? "Sin categoría",
                                      systemImage: b.category?.icon ?? "questionmark.circle")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(s.money) de \(b.limit.money)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: min(ratio, 1))
                                .tint(ratio > 1 ? .red : (ratio > 0.8 ? .orange : .green))
                            Text(b.limit - s >= 0
                                 ? "Quedan \((b.limit - s).money)"
                                 : "Excedido por \((s - b.limit).money)")
                                .font(.caption)
                                .foregroundStyle(b.limit - s >= 0 ? Color.secondary : Color.red)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(budgets[i]) }
                }
            }
            .overlay {
                if budgets.isEmpty {
                    ContentUnavailableView("Sin presupuestos",
                                           systemImage: "target",
                                           description: Text("Toca + para fijar un límite mensual por categoría."))
                }
            }
            .navigationTitle("Presupuestos")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showNew) { BudgetForm() }
            .sheet(item: $editing) { BudgetForm(budget: $0) }
        }
    }
}

struct BudgetForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.name) private var categories: [Category]

    var budget: Budget?
    @State private var category: Category?
    @State private var limitText: String

    init(budget: Budget? = nil) {
        self.budget = budget
        _category = State(initialValue: budget?.category)
        _limitText = State(initialValue: budget.map { String($0.limit) } ?? "")
    }

    private var limit: Double? {
        guard let v = parseAmount(limitText), v > 0 else { return nil }
        return v
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Categoría", selection: $category) {
                    Text("Elegir").tag(Category?.none)
                    ForEach(categories.filter { !$0.isIncome }) { c in
                        Label(c.name, systemImage: c.icon).tag(Optional(c))
                    }
                }
                TextField("Límite mensual", text: $limitText).keyboardType(.decimalPad)
            }
            .navigationTitle(budget == nil ? "Nuevo presupuesto" : "Editar presupuesto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }.disabled(limit == nil || category == nil)
                }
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
