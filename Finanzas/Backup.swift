import Foundation
import SwiftData

struct AccountDTO: Codable {
    var name: String
    var initialBalance: Double
    var colorHex: String
    var showInList: Bool
    var includeInTotal: Bool
    var createdAt: Date
}

struct CategoryDTO: Codable {
    var name: String
    var icon: String
    var colorHex: String
    var isIncome: Bool
}

struct MovementDTO: Codable {
    var amount: Double
    var kind: String
    var date: Date
    var note: String
    var account: Int?
    var toAccount: Int?
    var category: Int?
    var subcategory: String?
}

struct BudgetDTO: Codable {
    var category: Int?
    var limit: Double
}

struct RecurringDTO: Codable {
    var amount: Double
    var kind: String
    var note: String
    var account: Int?
    var toAccount: Int?
    var category: Int?
    var frequency: String
    var nextDate: Date
    var active: Bool
}

struct Backup: Codable {
    var accounts: [AccountDTO]
    var categories: [CategoryDTO]
    var movements: [MovementDTO]
    var budgets: [BudgetDTO]
    var recurring: [RecurringDTO]
}

enum BackupIO {
    static func makeBackup(_ context: ModelContext) throws -> Backup {
        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.createdAt)]))
        let cats = try context.fetch(FetchDescriptor<Category>())
        let moves = try context.fetch(FetchDescriptor<Movement>(sortBy: [SortDescriptor(\.date)]))
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let recs = try context.fetch(FetchDescriptor<Recurring>())

        var accIdx: [PersistentIdentifier: Int] = [:]
        for (i, a) in accounts.enumerated() { accIdx[a.persistentModelID] = i }
        var catIdx: [PersistentIdentifier: Int] = [:]
        for (i, c) in cats.enumerated() { catIdx[c.persistentModelID] = i }

        func ai(_ a: Account?) -> Int? { a.flatMap { accIdx[$0.persistentModelID] } }
        func ci(_ c: Category?) -> Int? { c.flatMap { catIdx[$0.persistentModelID] } }

        return Backup(
            accounts: accounts.map {
                AccountDTO(name: $0.name, initialBalance: $0.initialBalance, colorHex: $0.colorHex,
                           showInList: $0.showInList, includeInTotal: $0.includeInTotal, createdAt: $0.createdAt)
            },
            categories: cats.map {
                CategoryDTO(name: $0.name, icon: $0.icon, colorHex: $0.colorHex, isIncome: $0.isIncome)
            },
            movements: moves.map {
                MovementDTO(amount: $0.amount, kind: $0.kindRaw, date: $0.date, note: $0.note,
                            account: ai($0.account), toAccount: ai($0.toAccount), category: ci($0.category),
                            subcategory: $0.subcategory)
            },
            budgets: budgets.map { BudgetDTO(category: ci($0.category), limit: $0.limit) },
            recurring: recs.map {
                RecurringDTO(amount: $0.amount, kind: $0.kindRaw, note: $0.note,
                             account: ai($0.account), toAccount: ai($0.toAccount), category: ci($0.category),
                             frequency: $0.frequencyRaw, nextDate: $0.nextDate, active: $0.active)
            }
        )
    }

    static func jsonData(_ context: ModelContext) throws -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(try makeBackup(context))
    }

    static func decode(_ data: Data) throws -> Backup {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try dec.decode(Backup.self, from: data)
    }

    static func csv(_ context: ModelContext) throws -> String {
        let moves = try context.fetch(FetchDescriptor<Movement>(sortBy: [SortDescriptor(\.date)]))
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        func esc(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var out = "fecha,tipo,monto,cuenta,cuenta_destino,categoria,nota\n"
        for m in moves {
            let cols: [String] = [
                df.string(from: m.date),
                m.kind.label,
                String(m.amount),
                esc(m.account?.name ?? ""),
                esc(m.toAccount?.name ?? ""),
                esc(m.category?.name ?? ""),
                esc(m.note)
            ]
            out += cols.joined(separator: ",") + "\n"
        }
        return out
    }

    static func wipe(_ context: ModelContext) throws {
        try context.delete(model: Movement.self)
        try context.delete(model: Budget.self)
        try context.delete(model: Recurring.self)
        try context.delete(model: Account.self)
        try context.delete(model: Category.self)
        try context.save()
    }

    static func restore(_ b: Backup, into context: ModelContext) throws {
        try wipe(context)

        let accs = b.accounts.map {
            Account(name: $0.name, initialBalance: $0.initialBalance, colorHex: $0.colorHex,
                    showInList: $0.showInList, includeInTotal: $0.includeInTotal, createdAt: $0.createdAt)
        }
        let cats = b.categories.map {
            Category(name: $0.name, icon: $0.icon, colorHex: $0.colorHex, isIncome: $0.isIncome)
        }
        for a in accs { context.insert(a) }
        for c in cats { context.insert(c) }

        func acc(_ i: Int?) -> Account? {
            guard let i = i, i >= 0, i < accs.count else { return nil }
            return accs[i]
        }
        func cat(_ i: Int?) -> Category? {
            guard let i = i, i >= 0, i < cats.count else { return nil }
            return cats[i]
        }

        for m in b.movements {
            context.insert(Movement(amount: m.amount, kind: TxKind(rawValue: m.kind) ?? .expense,
                                    date: m.date, note: m.note,
                                    account: acc(m.account), toAccount: acc(m.toAccount), category: cat(m.category),
                                    subcategory: m.subcategory ?? ""))
        }
        for bd in b.budgets {
            context.insert(Budget(category: cat(bd.category), limit: bd.limit))
        }
        for r in b.recurring {
            context.insert(Recurring(amount: r.amount, kind: TxKind(rawValue: r.kind) ?? .expense,
                                     note: r.note, account: acc(r.account), toAccount: acc(r.toAccount),
                                     category: cat(r.category),
                                     frequency: Frequency(rawValue: r.frequency) ?? .monthly,
                                     nextDate: r.nextDate, active: r.active))
        }
        try context.save()
        UserDefaults.standard.set(true, forKey: "seeded")
    }
}
