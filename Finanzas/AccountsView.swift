import SwiftUI
import SwiftData

struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query private var moves: [Movement]
    @State private var showHidden = false
    @State private var showNew = false
    @State private var editing: Account?
    @State private var toDelete: Account?

    private var visible: [Account] { accounts.filter { $0.showInList } }
    private var hidden: [Account] { accounts.filter { !$0.showInList } }

    var body: some View {
        List {
            Section {
                ForEach(visible) { row($0) }
            }
            if showHidden && !hidden.isEmpty {
                Section("Ocultas") {
                    ForEach(hidden) { row($0) }
                }
            }
        }
        .navigationTitle("Cuentas")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack {
                    if !hidden.isEmpty {
                        Button { showHidden.toggle() } label: {
                            Image(systemName: showHidden ? "eye.slash" : "eye")
                        }
                    }
                    Button { showNew = true } label: { Image(systemName: "plus") }
                }
            }
        }
        .sheet(isPresented: $showNew) { AccountForm() }
        .sheet(item: $editing) { AccountForm(account: $0) }
        .confirmationDialog(
            "¿Eliminar cuenta?",
            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar cuenta y sus movimientos", role: .destructive) {
                if let a = toDelete { deleteAccount(a) }
            }
        }
    }

    @ViewBuilder
    private func row(_ a: Account) -> some View {
        Button { editing = a } label: {
            HStack {
                Circle().fill(Color(hex: a.colorHex)).frame(width: 12, height: 12)
                VStack(alignment: .leading) {
                    Text(a.name).foregroundStyle(.primary)
                    if !a.includeInTotal {
                        Text("Fuera del saldo total")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(Calc.balance(a, moves).money).foregroundStyle(.primary)
            }
        }
        .swipeActions {
            Button(role: .destructive) { toDelete = a } label: {
                Label("Eliminar", systemImage: "trash")
            }
        }
    }

    private func deleteAccount(_ a: Account) {
        let id = a.persistentModelID
        for m in moves where m.account?.persistentModelID == id || m.toAccount?.persistentModelID == id {
            context.delete(m)
        }
        let recs = (try? context.fetch(FetchDescriptor<Recurring>())) ?? []
        for r in recs where r.account?.persistentModelID == id || r.toAccount?.persistentModelID == id {
            context.delete(r)
        }
        context.delete(a)
        toDelete = nil
    }
}

struct AccountForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var moves: [Movement]

    var account: Account?
    @State private var name: String
    @State private var colorHex: String
    @State private var showInList: Bool
    @State private var includeInTotal: Bool
    @State private var amountText: String
    @State private var date: Date
    @State private var prepared = false

    init(account: Account? = nil) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _colorHex = State(initialValue: account?.colorHex ?? appPalette[0])
        _showInList = State(initialValue: account?.showInList ?? true)
        _includeInTotal = State(initialValue: account?.includeInTotal ?? true)
        _amountText = State(initialValue: account?.anchorDate != nil ? plainAmount(account?.anchorAmount ?? 0) : "")
        _date = State(initialValue: account?.anchorDate ?? Calendar.current.startOfDay(for: Date()))
    }

    private var start: Date { Calendar.current.startOfDay(for: date) }
    private var amount: Double { parseAmount(amountText) ?? 0 }

    /// Saldo de hoy si la cuenta tiene `amount` al inicio de `date`.
    private var resultingBalance: Double {
        guard let a = account else { return amount }
        let id = a.persistentModelID
        var b = amount
        for m in moves where m.done && m.date >= start {
            b += Calc.effect(m, on: id)
        }
        return b
    }

    private var equivalentInitial: Double {
        guard let a = account else { return amount }
        return Calc.equivalentInitial(a, moves, amount: amount, at: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $name)
                }

                Section {
                    HStack {
                        Text("Saldo")
                        Spacer()
                        TextField("0", text: $amountText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 160)
                    }
                    DatePicker("Al inicio del día", selection: $date, displayedComponents: .date)
                    Button("Poner en 0 el 1 de este mes") {
                        amountText = "0"
                        date = Date().startOfMonth
                    }
                } header: {
                    Text("Saldo en una fecha")
                } footer: {
                    Text("Escribe cuánto tenía (o quieres que tenga) la cuenta al empezar ese día. La app calcula sola el resto con tus movimientos, hacia adelante y hacia atrás.")
                }

                if account != nil {
                    Section("Resultado") {
                        LabeledContent("Saldo actual de la cuenta") {
                            Text(resultingBalance.money)
                                .foregroundStyle(resultingBalance < 0 ? Theme.expense : Color.primary)
                        }
                        LabeledContent("Saldo inicial equivalente", value: equivalentInitial.money)
                    }
                }

                Section("Color") { PalettePicker(selection: $colorHex) }
                Section {
                    Toggle("Mostrar en la lista", isOn: $showInList)
                    Toggle("Incluir en el saldo total", isOn: $includeInTotal)
                } footer: {
                    Text("Son ajustes independientes. Para una cuenta de ahorro: desactiva «Incluir en el saldo total» y tus transferencias hacia ella bajarán tu saldo disponible.")
                }
            }
            .navigationTitle(account == nil ? "Nueva cuenta" : "Editar cuenta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !prepared else { return }
                prepared = true
                // Cuenta sin saldo fijado: se propone su saldo real al inicio de hoy.
                if let a = account, a.anchorDate == nil {
                    amountText = plainAmount(round2(Calc.balance(a, moves, before: start)))
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let a = account {
            a.initialBalance = round2(equivalentInitial)
            a.anchorDate = start
            a.anchorAmount = amount
            a.name = n
            a.colorHex = colorHex
            a.showInList = showInList
            a.includeInTotal = includeInTotal
        } else {
            let a = Account(name: n, initialBalance: amount, colorHex: colorHex,
                            showInList: showInList, includeInTotal: includeInTotal)
            a.anchorDate = start
            a.anchorAmount = amount
            context.insert(a)
        }
        try? context.save()
        dismiss()
    }
}
