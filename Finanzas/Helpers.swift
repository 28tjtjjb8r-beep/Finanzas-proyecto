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

let adjustmentNote = "Ajuste de saldo"

func categoryLabel(_ c: Category?, _ sub: String) -> String {
    var s = c?.name ?? "Sin categoría"
    if !sub.isEmpty { s += " • " + sub }
    return s
}

extension Double {
    var money: String {
        let code = UserDefaults.standard.string(forKey: "currencyCode") ?? "MXN"
        return self.formatted(.currency(code: code))
    }
}

enum Calc {
    /// Efecto de un movimiento sobre una cuenta (positivo = entra dinero).
    static func effect(_ m: Movement, on id: PersistentIdentifier) -> Double {
        var d = 0.0
        switch m.kind {
        case .income:
            if m.account?.persistentModelID == id { d += m.amount }
        case .expense:
            if m.account?.persistentModelID == id { d -= m.amount }
        case .transfer:
            if m.account?.persistentModelID == id { d -= m.amount }
            if m.toAccount?.persistentModelID == id { d += m.amount }
        }
        return d
    }

    /// Saldo de una cuenta con los movimientos realizados.
    /// Sin `before`: saldo actual (incluye movimientos futuros ya realizados).
    /// Con `before`: saldo justo antes de esa fecha.
    /// Si la cuenta tiene saldo fijado en una fecha, se parte de ahí hacia adelante y hacia atrás.
    static func balance(_ a: Account, _ moves: [Movement], before: Date? = nil) -> Double {
        let id = a.persistentModelID
        if let anchor = a.anchorDate {
            var b = a.anchorAmount
            for m in moves where m.done {
                let e = effect(m, on: id)
                if e == 0 { continue }
                if m.date >= anchor {
                    if let lim = before, m.date >= lim { continue }
                    b += e
                } else if let lim = before, m.date >= lim {
                    b -= e
                }
            }
            return b
        }
        var b = a.initialBalance
        for m in moves where m.done {
            if let lim = before, m.date >= lim { continue }
            b += effect(m, on: id)
        }
        return b
    }

    /// Saldo inicial equivalente (sin fecha) a un saldo fijado en una fecha.
    static func equivalentInitial(_ a: Account, _ moves: [Movement], amount: Double, at date: Date) -> Double {
        let id = a.persistentModelID
        var net = 0.0
        for m in moves where m.done && m.date < date { net += effect(m, on: id) }
        return amount - net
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

/// Registra en cada categoría las subcategorías que ya usan los movimientos.
func syncSubcategories(_ context: ModelContext) {
    let moves = (try? context.fetch(FetchDescriptor<Movement>())) ?? []
    var changed = false
    for m in moves where !m.subcategory.isEmpty {
        if let c = m.category, !c.subcategories.contains(m.subcategory) {
            c.subcategories.append(m.subcategory)
            changed = true
        }
    }
    if changed { try? context.save() }
}

/// Crea (como pendientes) los movimientos que faltan de las series repetidas.
func materializeSeries(_ context: ModelContext) {
    let all = (try? context.fetch(FetchDescriptor<Recurring>())) ?? []
    let cal = Calendar.current
    let now = Date()

    for r in all {
        if r.uid.isEmpty {
            r.uid = UUID().uuidString
            r.anchorDate = r.nextDate
            r.generated = 0
        }
        guard r.active else { continue }

        let horizon: Date
        switch r.frequency {
        case .daily: horizon = cal.date(byAdding: .day, value: 45, to: now) ?? now
        case .weekly, .biweekly: horizon = cal.date(byAdding: .month, value: 6, to: now) ?? now
        case .monthly: horizon = cal.date(byAdding: .month, value: 12, to: now) ?? now
        case .yearly: horizon = cal.date(byAdding: .year, value: 3, to: now) ?? now
        }

        let target = r.count > 0 ? min(r.count, 400) : 400
        var n = r.generated
        while n < target {
            let d = r.date(at: n)
            if r.count == 0 && d > horizon { break }
            context.insert(Movement(amount: r.amount, kind: r.kind, date: d, note: r.note,
                                    account: r.account, toAccount: r.toAccount, category: r.category,
                                    subcategory: r.subcategory, done: false, ignored: r.ignored,
                                    observations: r.observations, tags: r.tags, seriesID: r.uid))
            n += 1
        }
        r.generated = n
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
