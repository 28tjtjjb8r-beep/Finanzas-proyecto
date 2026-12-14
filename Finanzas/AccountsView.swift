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
        NavigationStack {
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
                ToolbarItem(placement: .topBarLeading) {
                    if !hidden.isEmpty {
                        Button { showHidden.toggle() } label: {
                            Image(systemName: showHidden ? "eye.slash" : "eye")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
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

    var account: Account?
    @State private var name: String
    @State private var balanceText: String
    @State private var colorHex: String
    @State private var showInList: Bool
    @State private var includeInTotal: Bool

    init(account: Account? = nil) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _balanceText = State(initialValue: {
            guard let a = account, a.initialBalance != 0 else { return "" }
            return String(a.initialBalance)
        }())
        _colorHex = State(initialValue: account?.colorHex ?? appPalette[0])
        _showInList = State(initialValue: account?.showInList ?? true)
        _includeInTotal = State(initialValue: account?.includeInTotal ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $name)
                    TextField("Saldo inicial", text: $balanceText)
                        .keyboardType(.numbersAndPunctuation)
                }
                Section("Color") { PalettePicker(selection: $colorHex) }
                Section {
                    Toggle("Mostrar en la lista", isOn: $showInList)
                    Toggle("Incluir en el saldo total", isOn: $includeInTotal)
                } footer: {
                    Text("Son ajustes independientes. Para una cuenta de ahorro: desactiva \"Incluir en el saldo total\" y tus transferencias hacia ella bajarán tu saldo disponible.")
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
        }
    }

    private func save() {
        let bal = parseAmount(balanceText) ?? 0
        let n = name.trimmingCharacters(in: .whitespaces)
        if let a = account {
            a.name = n
            a.initialBalance = bal
            a.colorHex = colorHex
            a.showInList = showInList
            a.includeInTotal = includeInTotal
        } else {
            context.insert(Account(name: n, initialBalance: bal, colorHex: colorHex,
                                   showInList: showInList, includeInTotal: includeInTotal))
        }
        dismiss()
    }
}
