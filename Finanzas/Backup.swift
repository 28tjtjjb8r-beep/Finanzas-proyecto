import Foundation
import SwiftData

struct AccountDTO: Codable {
    var name: String
    var initialBalance: Double
    var colorHex: String
    var showInList: Bool
    var includeInTotal: Bool
    var createdAt: Date
    var anchorDate: Date?
    var anchorAmount: Double?
}

struct CategoryDTO: Codable {
    var name: String
    var icon: String
    var colorHex: String
    var isIncome: Bool
    var subcategories: [String]?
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
    var done: Bool?
    var ignored: Bool?
    var observations: String?
    var tags: String?
    var seriesID: String?
    var attachmentName: String?
    var attachmentData: Data?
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
    var subcategory: String?
    var frequency: String
    var nextDate: Date
    var active: Bool
    var uid: String?
    var anchorDate: Date?
    var count: Int?
    var generated: Int?
    var observations: String?
    var tags: String?
    var ignored: Bool?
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

        let accountDTOs = accounts.map { (a: Account) -> AccountDTO in
            AccountDTO(name: a.name, initialBalance: a.initialBalance, colorHex: a.colorHex,
                       showInList: a.showInList, includeInTotal: a.includeInTotal, createdAt: a.createdAt,
                       anchorDate: a.anchorDate, anchorAmount: a.anchorAmount)
        }
        let categoryDTOs = cats.map { (c: Category) -> CategoryDTO in
            CategoryDTO(name: c.name, icon: c.icon, colorHex: c.colorHex, isIncome: c.isIncome,
                        subcategories: c.subcategories)
        }
        let movementDTOs = moves.map { (m: Movement) -> MovementDTO in
            MovementDTO(amount: m.amount, kind: m.kindRaw, date: m.date, note: m.note,
                        account: ai(m.account), toAccount: ai(m.toAccount), category: ci(m.category),
                        subcategory: m.subcategory, done: m.done, ignored: m.ignored,
                        observations: m.observations, tags: m.tags, seriesID: m.seriesID,
                        attachmentName: m.attachmentName, attachmentData: m.attachmentData)
        }
        let budgetDTOs = budgets.map { (b: Budget) -> BudgetDTO in
            BudgetDTO(category: ci(b.category), limit: b.limit)
        }
        let recurringDTOs = recs.map { (r: Recurring) -> RecurringDTO in
            RecurringDTO(amount: r.amount, kind: r.kindRaw, note: r.note,
                         account: ai(r.account), toAccount: ai(r.toAccount), category: ci(r.category),
                         subcategory: r.subcategory, frequency: r.frequencyRaw, nextDate: r.nextDate,
                         active: r.active, uid: r.uid, anchorDate: r.anchorDate, count: r.count,
                         generated: r.generated, observations: r.observations, tags: r.tags,
                         ignored: r.ignored)
        }

        return Backup(accounts: accountDTOs, categories: categoryDTOs, movements: movementDTOs,
                      budgets: budgetDTOs, recurring: recurringDTOs)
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

    // MARK: CSV con el mismo formato que los informes de Mobills
    // Columnas: Fecha;Descripción;Valor;Cuenta;Categoria;Subcategoria;Tags
    // UTF-16 (con BOM), separador «;», fechas dd/MM/aaaa y decimales con coma.

    private static let exportDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd/MM/yyyy"
        return f
    }()

    static func csvValue(_ v: Double) -> String {
        String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }

    static func csvField(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func csvLine(_ fields: [String]) -> String {
        fields.map { csvField($0) }.joined(separator: ";") + "\n"
    }

    static func csvText(_ context: ModelContext) throws -> String {
        let moves = try context.fetch(FetchDescriptor<Movement>(sortBy: [SortDescriptor(\.date, order: .reverse)]))
        var out = csvLine(["Fecha", "Descripción", "Valor", "Cuenta", "Categoria", "Subcategoria", "Tags"])
        for m in moves {
            let day = exportDate.string(from: m.date)
            let tags = m.tagList.joined(separator: ", ")
            switch m.kind {
            case .expense, .income:
                let signed = m.kind == .expense ? -m.amount : m.amount
                out += csvLine([day, m.note, csvValue(signed), m.account?.name ?? "",
                                m.category?.name ?? "", m.subcategory, tags])
            case .transfer:
                out += csvLine([day, m.note, csvValue(-m.amount), m.account?.name ?? "",
                                "Transferencia", "", tags])
                out += csvLine([day, m.note, csvValue(m.amount), m.toAccount?.name ?? "",
                                "Transferencia", "", tags])
            }
        }
        return out
    }

    static func csvData(_ context: ModelContext) throws -> Data {
        var text = try csvText(context)
        // El informe original no termina con salto de línea.
        if text.hasSuffix("\n") { text.removeLast() }
        var data = Data([0xFF, 0xFE])
        if let body = text.data(using: .utf16LittleEndian) {
            data.append(body)
        }
        return data
    }

    static func wipe(_ context: ModelContext) throws {
        try context.delete(model: Movement.self)
        try context.delete(model: Budget.self)
        try context.delete(model: Recurring.self)
        try context.delete(model: Account.self)
        try context.delete(model: Category.self)
        try context.save()
    }

    /// Borra solo los movimientos y series (conserva cuentas, categorías y presupuestos).
    static func wipeMovements(_ context: ModelContext) throws {
        try context.delete(model: Movement.self)
        try context.delete(model: Recurring.self)
        let accounts = try context.fetch(FetchDescriptor<Account>())
        for a in accounts {
            a.anchorDate = nil
            a.anchorAmount = 0
            a.initialBalance = 0
        }
        try context.save()
    }

    /// Borra todo y vuelve a crear las categorías y la cuenta iniciales.
    static func wipeAll(_ context: ModelContext) throws {
        try wipe(context)
        UserDefaults.standard.set(false, forKey: "seeded")
        seedIfNeeded(context)
    }

    static func restore(_ b: Backup, into context: ModelContext) throws {
        try wipe(context)

        var accs: [Account] = []
        for a in b.accounts {
            let acc = Account(name: a.name, initialBalance: a.initialBalance, colorHex: a.colorHex,
                              showInList: a.showInList, includeInTotal: a.includeInTotal,
                              createdAt: a.createdAt)
            acc.anchorDate = a.anchorDate
            acc.anchorAmount = a.anchorAmount ?? 0
            accs.append(acc)
        }
        var cats: [Category] = []
        for c in b.categories {
            let cat = Category(name: c.name, icon: c.icon, colorHex: c.colorHex, isIncome: c.isIncome)
            cat.subcategories = c.subcategories ?? []
            cats.append(cat)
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
            let mv = Movement(amount: m.amount, kind: TxKind(rawValue: m.kind) ?? .expense,
                              date: m.date, note: m.note,
                              account: acc(m.account), toAccount: acc(m.toAccount), category: cat(m.category),
                              subcategory: m.subcategory ?? "",
                              done: m.done ?? true, ignored: m.ignored ?? false,
                              observations: m.observations ?? "", tags: m.tags ?? "",
                              seriesID: m.seriesID ?? "")
            mv.attachmentName = m.attachmentName ?? ""
            mv.attachmentData = m.attachmentData
            context.insert(mv)
        }
        for bd in b.budgets {
            context.insert(Budget(category: cat(bd.category), limit: bd.limit))
        }
        for r in b.recurring {
            let rec = Recurring(amount: r.amount, kind: TxKind(rawValue: r.kind) ?? .expense,
                                note: r.note, account: acc(r.account), toAccount: acc(r.toAccount),
                                category: cat(r.category), subcategory: r.subcategory ?? "",
                                frequency: Frequency(rawValue: r.frequency) ?? .monthly,
                                anchorDate: r.anchorDate ?? r.nextDate,
                                count: r.count ?? 0, generated: r.generated ?? 0,
                                uid: r.uid ?? "", active: r.active)
            rec.nextDate = r.nextDate
            rec.observations = r.observations ?? ""
            rec.tags = r.tags ?? ""
            rec.ignored = r.ignored ?? false
            context.insert(rec)
        }
        try context.save()
        UserDefaults.standard.set(true, forKey: "seeded")
    }
}
