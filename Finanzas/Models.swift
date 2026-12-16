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
    case weekly, biweekly, monthly, yearly

    var label: String {
        switch self {
        case .weekly: return "Semanal"
        case .biweekly: return "Cada 2 semanas"
        case .monthly: return "Mensual"
        case .yearly: return "Anual"
        }
    }

    func next(after d: Date) -> Date {
        let c = Calendar.current
        switch self {
        case .weekly: return c.date(byAdding: .weekOfYear, value: 1, to: d) ?? d.addingTimeInterval(604_800)
        case .biweekly: return c.date(byAdding: .weekOfYear, value: 2, to: d) ?? d.addingTimeInterval(1_209_600)
        case .monthly: return c.date(byAdding: .month, value: 1, to: d) ?? d.addingTimeInterval(2_592_000)
        case .yearly: return c.date(byAdding: .year, value: 1, to: d) ?? d.addingTimeInterval(31_536_000)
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

    var kind: TxKind {
        get { TxKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    init(amount: Double,
         kind: TxKind,
         date: Date = Date(),
         note: String = "",
         account: Account? = nil,
         toAccount: Account? = nil,
         category: Category? = nil,
         subcategory: String = "") {
        self.subcategory = subcategory
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.date = date
        self.note = note
        self.account = account
        self.toAccount = toAccount
        self.category = category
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

@Model
final class Recurring {
    var amount: Double
    var kindRaw: String
    var note: String
    var account: Account?
    var toAccount: Account?
    var category: Category?
    var frequencyRaw: String
    var nextDate: Date
    var active: Bool

    var kind: TxKind {
        get { TxKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }
    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    init(amount: Double,
         kind: TxKind,
         note: String = "",
         account: Account? = nil,
         toAccount: Account? = nil,
         category: Category? = nil,
         frequency: Frequency = .monthly,
         nextDate: Date = Date(),
         active: Bool = true) {
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.note = note
        self.account = account
        self.toAccount = toAccount
        self.category = category
        self.frequencyRaw = frequency.rawValue
        self.nextDate = nextDate
        self.active = active
    }
}
