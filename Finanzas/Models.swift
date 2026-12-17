import Foundation
import SwiftData

enum TxKind: String, CaseIterable {
    case expense, income, transfer

    var label: String {
        switch self {
        case .expense: return "Gasto"
        case .income: return "Ingreso"
        case .transfer: return "Transferencia"
        }
    }
}

enum Frequency: String, CaseIterable {
    case daily, weekly, biweekly, monthly, yearly

    /// Las que se ofrecen en el selector de período.
    static let selectable: [Frequency] = [.daily, .weekly, .monthly, .yearly]

    var label: String {
        switch self {
        case .daily: return "Diario"
        case .weekly: return "Semanal"
        case .biweekly: return "Cada 2 semanas"
        case .monthly: return "Mensual"
        case .yearly: return "Anual"
        }
    }

    /// Fecha de la repetición número `n` contada desde la fecha original.
    /// Con meses, si el mes no tiene ese día se usa el último día y luego se vuelve al día original
    /// (31 ene → 28 feb → 31 mar).
    func date(from anchor: Date, step n: Int) -> Date {
        let c = Calendar.current
        switch self {
        case .daily: return c.date(byAdding: .day, value: n, to: anchor) ?? anchor
        case .weekly: return c.date(byAdding: .weekOfYear, value: n, to: anchor) ?? anchor
        case .biweekly: return c.date(byAdding: .weekOfYear, value: 2 * n, to: anchor) ?? anchor
        case .monthly: return c.date(byAdding: .month, value: n, to: anchor) ?? anchor
        case .yearly: return c.date(byAdding: .year, value: n, to: anchor) ?? anchor
        }
    }
}

@Model
final class Account {
    var name: String
    var initialBalance: Double
    var colorHex: String
    /// Controla si aparece en la lista principal de cuentas.
    var showInList: Bool
    /// Controla, de forma independiente, si suma al saldo total.
    var includeInTotal: Bool
    var createdAt: Date
    /// Si existe: la cuenta tiene `anchorAmount` al inicio de este día y todo se calcula a partir de ahí.
    var anchorDate: Date? = nil
    var anchorAmount: Double = 0

    init(name: String,
         initialBalance: Double = 0,
         colorHex: String = "#4F8EF7",
         showInList: Bool = true,
         includeInTotal: Bool = true,
         createdAt: Date = Date()) {
        self.name = name
        self.initialBalance = initialBalance
        self.colorHex = colorHex
        self.showInList = showInList
        self.includeInTotal = includeInTotal
        self.createdAt = createdAt
    }
}

@Model
final class Category {
    var name: String
    var icon: String
    var colorHex: String
    var isIncome: Bool
    var subcategories: [String] = []

    init(name: String, icon: String, colorHex: String, isIncome: Bool) {
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
        self.isIncome = isIncome
    }
}

@Model
final class Movement {
    var amount: Double
    var kindRaw: String
    var date: Date
    var note: String
    var account: Account?
    var toAccount: Account?
    var category: Category?
    var subcategory: String = ""
    /// false = pendiente (no afecta el saldo de la cuenta hasta marcarlo como realizado).
    var done: Bool = true
    /// true = no cuenta en totales, gráficas ni presupuestos (el saldo de la cuenta sí cambia).
    var ignored: Bool = false
    var observations: String = ""
    /// Etiquetas separadas por coma.
    var tags: String = ""
    /// Identificador de la serie repetida a la que pertenece (vacío si no es repetido).
    var seriesID: String = ""
    var attachmentName: String = ""
    @Attribute(.externalStorage) var attachmentData: Data?

    var kind: TxKind {
        get { TxKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var tagList: [String] {
        tags.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var countsInStats: Bool { done && !ignored }
    var hasAttachment: Bool { !attachmentName.isEmpty }

    init(amount: Double,
         kind: TxKind,
         date: Date = Date(),
         note: String = "",
         account: Account? = nil,
         toAccount: Account? = nil,
         category: Category? = nil,
         subcategory: String = "",
         done: Bool = true,
         ignored: Bool = false,
         observations: String = "",
         tags: String = "",
         seriesID: String = "") {
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.date = date
        self.note = note
        self.account = account
        self.toAccount = toAccount
        self.category = category
        self.subcategory = subcategory
        self.done = done
        self.ignored = ignored
        self.observations = observations
        self.tags = tags
        self.seriesID = seriesID
    }
}

@Model
final class Budget {
    var category: Category?
    var limit: Double

    init(category: Category?, limit: Double) {
        self.category = category
        self.limit = limit
    }
}

/// Serie de movimientos repetidos. Los movimientos se crean como pendientes en cada fecha.
@Model
final class Recurring {
    var amount: Double
    var kindRaw: String
    var note: String
    var account: Account?
    var toAccount: Account?
    var category: Category?
    var subcategory: String = ""
    var frequencyRaw: String
    var nextDate: Date            // heredado de la versión anterior (ya no se usa)
    var active: Bool
    var uid: String = ""
    var anchorDate: Date = Date()
    /// Cantidad total de movimientos (0 = indefinido).
    var count: Int = 0
    /// Cuántos movimientos de la serie ya se crearon.
    var generated: Int = 0
    var observations: String = ""
    var tags: String = ""
    var ignored: Bool = false

    var kind: TxKind {
        get { TxKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }
    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    func date(at n: Int) -> Date {
        frequency.date(from: anchorDate, step: n)
    }

    init(amount: Double,
         kind: TxKind,
         note: String = "",
         account: Account? = nil,
         toAccount: Account? = nil,
         category: Category? = nil,
         subcategory: String = "",
         frequency: Frequency = .monthly,
         anchorDate: Date = Date(),
         count: Int = 0,
         generated: Int = 0,
         uid: String = UUID().uuidString,
         active: Bool = true) {
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.note = note
        self.account = account
        self.toAccount = toAccount
        self.category = category
        self.subcategory = subcategory
        self.frequencyRaw = frequency.rawValue
        self.nextDate = anchorDate
        self.anchorDate = anchorDate
        self.count = count
        self.generated = generated
        self.uid = uid
        self.active = active
    }
}
