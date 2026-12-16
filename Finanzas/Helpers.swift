import SwiftUI
import SwiftData

let appPalette = ["#4F8EF7", "#34C759", "#FF9500", "#FF3B30", "#AF52DE",
                  "#FF2D55", "#5AC8FA", "#FFCC00", "#8E8E93", "#00A699"]

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

extension Date {
    var startOfMonth: Date {
        Calendar.current.dateInterval(of: .month, for: self)?.start ?? self
    }
}

func parseAmount(_ s: String) -> Double? {
    Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
}

func plainAmount(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(v)
}

extension Double {
    var money: String {
        let code = UserDefaults.standard.string(forKey: "currencyCode") ?? "MXN"
        return self.formatted(.currency(code: code))
    }
}

enum Calc {
    /// Saldo de una cuenta: saldo inicial + ingresos - gastos + transferencias recibidas - enviadas.
    static func balance(_ a: Account, _ moves: [Movement]) -> Double {
        var b = a.initialBalance
        let id = a.persistentModelID
        for m in moves {
            switch m.kind {
            case .income:
                if m.account?.persistentModelID == id { b += m.amount }
            case .expense:
                if m.account?.persistentModelID == id { b -= m.amount }
            case .transfer:
                if m.account?.persistentModelID == id { b -= m.amount }
                if m.toAccount?.persistentModelID == id { b += m.amount }
            }
        }
        return b
    }
}

func seedIfNeeded(_ context: ModelContext) {
    if UserDefaults.standard.bool(forKey: "seeded") { return }
    let catCount = (try? context.fetchCount(FetchDescriptor<Category>())) ?? 0
    if catCount == 0 {
        let defaults: [(String, String, String, Bool)] = [
            ("Comida", "fork.knife", "#FF9500", false),
            ("Transporte", "car.fill", "#4F8EF7", false),
            ("Casa", "house.fill", "#AF52DE", false),
            ("Salud", "cross.case.fill", "#FF3B30", false),
            ("Ocio", "gamecontroller.fill", "#FF2D55", false),
            ("Compras", "bag.fill", "#5AC8FA", false),
            ("Servicios", "bolt.fill", "#FFCC00", false),
            ("Educación", "book.fill", "#00A699", false),
            ("Otros", "ellipsis.circle.fill", "#8E8E93", false),
            ("Salario", "banknote.fill", "#34C759", true),
            ("Extras", "plus.circle.fill", "#00A699", true),
            ("Otros ingresos", "ellipsis.circle.fill", "#8E8E93", true)
        ]
        for d in defaults {
            context.insert(Category(name: d.0, icon: d.1, colorHex: d.2, isIncome: d.3))
        }
    }
    let accCount = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
    if accCount == 0 {
        context.insert(Account(name: "Efectivo", colorHex: "#34C759"))
    }
    try? context.save()
    UserDefaults.standard.set(true, forKey: "seeded")
}

/// Crea los movimientos de las transacciones recurrentes que ya vencieron.
func processRecurring(_ context: ModelContext) {
    let all = (try? context.fetch(FetchDescriptor<Recurring>())) ?? []
    let now = Date()
    for r in all where r.active {
        var n = 0
        while r.nextDate <= now && n < 400 {
            context.insert(Movement(amount: r.amount, kind: r.kind, date: r.nextDate, note: r.note,
                                    account: r.account, toAccount: r.toAccount, category: r.category))
            r.nextDate = r.frequency.next(after: r.nextDate)
            n += 1
        }
    }
    try? context.save()
}

struct PalettePicker: View {
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(appPalette, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(Color.primary, lineWidth: selection == hex ? 3 : 0))
                        .onTapGesture { selection = hex }
                }
            }
            .padding(.vertical, 4)
        }
    }
}
