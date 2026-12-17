import SwiftUI
import SwiftData
import Compression

// MARK: - Errores

enum ImportError: LocalizedError {
    case legacyXLS, badFile, noHeader, empty

    var errorDescription: String? {
        switch self {
        case .legacyXLS:
            return "Este es un archivo .xls antiguo. Ábrelo en Excel o Numbers y guárdalo como .xlsx (o como CSV) e inténtalo de nuevo."
        case .badFile:
            return "No se pudo abrir el archivo."
        case .noHeader:
            return "No encontré las columnas «Fecha» y «Valor» en la primera fila."
        case .empty:
            return "El archivo no tiene movimientos válidos."
        }
    }
}

enum ImportCell {
    case empty
    case text(String)
    case number(Double)
}

// MARK: - Lector ZIP mínimo (para .xlsx)

struct MiniZip {
    private struct Entry {
        let method: Int
        let compSize: Int
        let size: Int
        let offset: Int
    }

    private let bytes: [UInt8]
    private let entries: [String: Entry]

    var names: [String] { Array(entries.keys) }

    private static func u16(_ b: [UInt8], _ i: Int) -> Int {
        guard i >= 0, i + 1 < b.count else { return 0 }
        return Int(b[i]) + (Int(b[i + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> Int {
        guard i >= 0, i + 3 < b.count else { return 0 }
        let b0 = Int(b[i])
        let b1 = Int(b[i + 1]) << 8
        let b2 = Int(b[i + 2]) << 16
        let b3 = Int(b[i + 3]) << 24
        return b0 + b1 + b2 + b3
    }

    init?(data: Data) {
        let b = [UInt8](data)
        let n = b.count
        guard n >= 22 else { return nil }

        var eocd = -1
        var i = n - 22
        let lowest = max(0, n - 22 - 65535)
        while i >= lowest {
            if MiniZip.u32(b, i) == 0x06054b50 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { return nil }

        let count = MiniZip.u16(b, eocd + 10)
        var p = MiniZip.u32(b, eocd + 16)
        var found: [String: Entry] = [:]

        for _ in 0..<count {
            guard p + 46 <= n, MiniZip.u32(b, p) == 0x02014b50 else { return nil }
            let method = MiniZip.u16(b, p + 10)
            let compSize = MiniZip.u32(b, p + 20)
            let size = MiniZip.u32(b, p + 24)
            let nameLen = MiniZip.u16(b, p + 28)
            let extraLen = MiniZip.u16(b, p + 30)
            let commentLen = MiniZip.u16(b, p + 32)
            let offset = MiniZip.u32(b, p + 42)
            guard p + 46 + nameLen <= n else { return nil }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            found[name] = Entry(method: method, compSize: compSize, size: size, offset: offset)
            p += 46 + nameLen + extraLen + commentLen
        }

        self.bytes = b
        self.entries = found
    }

    func extract(_ name: String) -> Data? {
        guard let e = entries[name] else { return nil }
        let lo = e.offset
        guard lo + 30 <= bytes.count, MiniZip.u32(bytes, lo) == 0x04034b50 else { return nil }
        let nameLen = MiniZip.u16(bytes, lo + 26)
        let extraLen = MiniZip.u16(bytes, lo + 28)
        let start = lo + 30 + nameLen + extraLen
        let end = start + e.compSize
        guard start <= end, end <= bytes.count else { return nil }
        let comp = Array(bytes[start..<end])

        if e.method == 0 { return Data(comp) }
        guard e.method == 8 else { return nil }
        if e.size == 0 { return Data() }

        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: e.size)
        defer { dst.deallocate() }
        let written = comp.withUnsafeBufferPointer { src -> Int in
            guard let base = src.baseAddress else { return 0 }
            return compression_decode_buffer(dst, e.size, base, comp.count, nil, COMPRESSION_ZLIB)
        }
        guard written == e.size else { return nil }
        return Data(bytes: dst, count: written)
    }
}

// MARK: - Lector XLSX

private func localName(_ s: String) -> String {
    if let i = s.lastIndex(of: ":") { return String(s[s.index(after: i)...]) }
    return s
}

private func stripBOM(_ d: Data) -> Data {
    let b = [UInt8](d.prefix(3))
    if b.count == 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { return d.dropFirst(3) }
    return d
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inSI = false
    private var inT = false
    private var inPhonetic = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch localName(elementName) {
        case "si": inSI = true; current = ""
        case "t": if inSI && !inPhonetic { inT = true }
        case "rPh": inPhonetic = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inT { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch localName(elementName) {
        case "t": inT = false
        case "rPh": inPhonetic = false
        case "si": strings.append(current); inSI = false
        default: break
        }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    let shared: [String]
    var rows: [[ImportCell]] = []

    private var cells: [Int: ImportCell] = [:]
    private var col = 0
    private var lastCol = -1
    private var type = ""
    private var buf = ""
    private var inV = false
    private var inT = false
    private var inIS = false

    init(shared: [String]) { self.shared = shared }

    static func colIndex(_ ref: String) -> Int {
        var n = 0
        for ch in ref.unicodeScalars {
            let v = Int(ch.value)
            if v >= 65 && v <= 90 { n = n * 26 + (v - 64) }
            else if v >= 97 && v <= 122 { n = n * 26 + (v - 96) }
            else { break }
        }
        return max(n - 1, 0)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch localName(elementName) {
        case "row":
            cells = [:]
            lastCol = -1
        case "c":
            type = attributeDict["t"] ?? ""
            if let r = attributeDict["r"] {
                col = SheetParser.colIndex(r)
            } else {
                col = lastCol + 1
            }
            lastCol = col
            buf = ""
        case "v": inV = true
        case "is": inIS = true
        case "t": if inIS { inT = true }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inV || inT { buf += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch localName(elementName) {
        case "v": inV = false
        case "t": inT = false
        case "is": inIS = false
        case "c":
            let value: ImportCell
            switch type {
            case "s":
                if let i = Int(buf.trimmingCharacters(in: .whitespacesAndNewlines)), i >= 0, i < shared.count {
                    value = .text(shared[i])
                } else {
                    value = .empty
                }
            case "inlineStr", "str":
                value = buf.isEmpty ? .empty : .text(buf)
            case "e":
                value = .empty
            case "b":
                value = .number(buf == "1" ? 1 : 0)
            default:
                if buf.isEmpty { value = .empty }
                else if let d = Double(buf) { value = .number(d) }
                else { value = .text(buf) }
            }
            cells[col] = value
        case "row":
            let maxCol = cells.keys.max() ?? -1
            if maxCol < 0 {
                rows.append([])
            } else {
                rows.append((0...maxCol).map { cells[$0] ?? .empty })
            }
        default: break
        }
    }
}

enum XLSXReader {
    static func rows(_ data: Data) throws -> [[ImportCell]] {
        guard let zip = MiniZip(data: data) else { throw ImportError.badFile }

        var shared: [String] = []
        if let ss = zip.extract("xl/sharedStrings.xml") {
            let p = SharedStringsParser()
            let xp = XMLParser(data: stripBOM(ss))
            xp.delegate = p
            xp.parse()
            shared = p.strings
        }

        let sheetNames = zip.names
            .filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }
            .sorted()
        let first = sheetNames.contains("xl/worksheets/sheet1.xml") ? "xl/worksheets/sheet1.xml" : sheetNames.first
        guard let sheetName = first, let sheetData = zip.extract(sheetName) else { throw ImportError.badFile }

        let sp = SheetParser(shared: shared)
        let xp = XMLParser(data: stripBOM(sheetData))
        xp.delegate = sp
        xp.parse()
        return sp.rows
    }
}

// MARK: - Lector CSV

enum CSVReader {
    static func decode(_ data: Data) -> String? {
        let b = [UInt8](data.prefix(3))
        if b.count >= 2 && b[0] == 0xFF && b[1] == 0xFE {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if b.count >= 2 && b[0] == 0xFE && b[1] == 0xFF {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    static func rows(_ data: Data) throws -> [[ImportCell]] {
        guard let text = decode(data) else { throw ImportError.badFile }
        let firstLine = text.prefix { $0 != "\n" }
        var delimiter: Character = ","
        var best = 0
        for d: Character in [";", ",", "\t"] {
            let c = firstLine.filter { $0 == d }.count
            if c > best { best = c; delimiter = d }
        }
        return parse(text, delimiter: delimiter).map { row in
            row.map { field -> ImportCell in
                let t = field.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? .empty : .text(t)
            }
        }
    }

    static func parse(_ text: String, delimiter: Character) -> [[String]] {
        guard let delim = delimiter.unicodeScalars.first else { return [] }
        let s = Array(text.unicodeScalars)
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var i = 0

        while i < s.count {
            let c = s[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < s.count && s[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == delim {
                    row.append(String(field))
                    field = String.UnicodeScalarView()
                } else if c == "\n" {
                    row.append(String(field))
                    field = String.UnicodeScalarView()
                    rows.append(row)
                    row = []
                } else if c == "\r" {
                    // se ignora
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(String(field))
            rows.append(row)
        }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }
}

// MARK: - Interpretación de columnas

struct ImportRow {
    var date: Date
    var amount: Double      // con signo: negativo = gasto, positivo = ingreso
    var desc: String
    var account: String
    var category: String
    var subcategory: String
    var tags: String
    var observations: String
}

struct ParsedImport {
    var rows: [ImportRow]
    var skipped: Int
    var accountNames: [String]
    var firstDate: Date?
    var lastDate: Date?

    var totalIncome: Double { rows.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount } }
    var totalExpense: Double { rows.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount } }
}

func normKey(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
}

enum ImportParser {
    private struct Cols {
        var date = -1
        var desc = -1
        var amount = -1
        var account = -1
        var category = -1
        var sub = -1
        var tags = -1
        var obs = -1
    }

    static func parse(_ data: Data, fileName: String) throws -> ParsedImport {
        let head = [UInt8](data.prefix(4))
        let rows: [[ImportCell]]
        if head.count >= 2 && head[0] == 0x50 && head[1] == 0x4B {
            rows = try XLSXReader.rows(data)
        } else if head.count >= 4 && head[0] == 0xD0 && head[1] == 0xCF && head[2] == 0x11 && head[3] == 0xE0 {
            throw ImportError.legacyXLS
        } else {
            rows = try CSVReader.rows(data)
        }
        return try map(rows)
    }

    static func map(_ rows: [[ImportCell]]) throws -> ParsedImport {
        var headerIndex = -1
        var cols = Cols()

        for (idx, r) in rows.prefix(10).enumerated() {
            var c = Cols()
            for (j, headerCell) in r.enumerated() {
                let n = normKey(text(headerCell))
                if ["fecha", "date"].contains(n) { c.date = j }
                else if ["descripcion", "description", "concepto"].contains(n) { c.desc = j }
                else if ["valor", "monto", "importe", "amount", "value"].contains(n) { c.amount = j }
                else if ["cuenta", "account"].contains(n) { c.account = j }
                else if ["categoria", "category"].contains(n) { c.category = j }
                else if ["subcategoria", "subcategory"].contains(n) { c.sub = j }
                else if ["tags", "etiquetas"].contains(n) { c.tags = j }
                else if ["observaciones", "observacion", "notas", "nota", "notes", "observacoes", "observacao"].contains(n) { c.obs = j }
            }
            if c.date >= 0 && c.amount >= 0 {
                headerIndex = idx
                cols = c
                break
            }
        }
        guard headerIndex >= 0 else { throw ImportError.noHeader }

        func cell(_ r: [ImportCell], _ i: Int) -> ImportCell? {
            (i >= 0 && i < r.count) ? r[i] : nil
        }

        var out: [ImportRow] = []
        var skipped = 0
        var names: [String] = []
        var seen = Set<String>()

        for r in rows.dropFirst(headerIndex + 1) {
            let hasContent = r.contains { c in
                if case .empty = c { return false }
                return true
            }
            if !hasContent { continue }

            guard let d = date(cell(r, cols.date)),
                  let a = number(cell(r, cols.amount)),
                  a != 0 else {
                skipped += 1
                continue
            }
            var acc = text(cell(r, cols.account))
            if acc.isEmpty { acc = "Importado" }
            if !seen.contains(acc) {
                seen.insert(acc)
                names.append(acc)
            }
            out.append(ImportRow(date: d, amount: a,
                                 desc: text(cell(r, cols.desc)),
                                 account: acc,
                                 category: text(cell(r, cols.category)),
                                 subcategory: text(cell(r, cols.sub)),
                                 tags: text(cell(r, cols.tags)),
                                 observations: text(cell(r, cols.obs))))
        }
        guard !out.isEmpty else { throw ImportError.empty }

        let dates = out.map { $0.date }
        return ParsedImport(rows: out, skipped: skipped, accountNames: names,
                            firstDate: dates.min(), lastDate: dates.max())
    }

    // Valores

    static func text(_ c: ImportCell?) -> String {
        switch c {
        case .text(let s)?: return s.trimmingCharacters(in: .whitespacesAndNewlines)
        case .number(let d)?: return plainAmount(d)
        default: return ""
        }
    }

    static func number(_ c: ImportCell?) -> Double? {
        switch c {
        case .number(let d)?: return d
        case .text(let s)?: return parseLocaleNumber(s)
        default: return nil
        }
    }

    static func parseLocaleNumber(_ raw: String) -> Double? {
        var s = raw.replacingOccurrences(of: "\u{2212}", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") {
            negative = true
            s = String(s.dropFirst().dropLast())
        }
        s = s.filter { $0.isNumber || $0 == "." || $0 == "," || $0 == "-" || $0 == "+" }
        if s.hasPrefix("-") || s.hasSuffix("-") { negative = true }
        s = s.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "+", with: "")
        if s.isEmpty { return nil }

        let lastDot = s.lastIndex(of: ".")
        let lastComma = s.lastIndex(of: ",")
        var normalized = s

        if let d = lastDot, let c = lastComma {
            if c > d {
                normalized = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = s.replacingOccurrences(of: ",", with: "")
            }
        } else if lastComma != nil {
            let parts = s.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2 && parts[1].count != 3 {
                normalized = s.replacingOccurrences(of: ",", with: ".")
            } else {
                normalized = s.replacingOccurrences(of: ",", with: "")
            }
        } else if lastDot != nil {
            let parts = s.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count > 2 {
                normalized = s.replacingOccurrences(of: ".", with: "")
            }
        }

        guard let v = Double(normalized) else { return nil }
        return negative ? -abs(v) : v
    }

    private static func makeDate(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        guard (1...12).contains(m), (1...31).contains(d), y >= 1990, y <= 2200 else { return nil }
        return Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    static func date(_ c: ImportCell?) -> Date? {
        switch c {
        case .number(let serial)?:
            guard serial > 20000 && serial < 80000 else { return nil }
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(identifier: "UTC") ?? .current
            let base = Date(timeIntervalSince1970: (serial.rounded(.down) - 25569) * 86400)
            let comps = utc.dateComponents([.year, .month, .day], from: base)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { return nil }
            return makeDate(y, m, d)
        case .text(let s)?:
            let parts = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard parts.count >= 3 else { return nil }
            if parts[0] > 31 {
                return makeDate(parts[0], parts[1], parts[2])        // año-mes-día
            }
            var y = parts[2]
            if y < 100 { y += 2000 }
            return makeDate(y, parts[1], parts[0])                   // día/mes/año
        default:
            return nil
        }
    }
}

// MARK: - Ejecución de la importación

enum AccountChoice: Hashable {
    case new
    case existing(PersistentIdentifier)
}

struct ImportResult {
    var inserted = 0
    var duplicates = 0
    var newAccounts = 0
    var newCategories = 0
}

enum ImportRunner {
    private static func categoryStyle(_ name: String, isIncome: Bool, index: Int) -> (String, String) {
        let n = normKey(name)
        let table: [(String, String, String)] = [
            ("comida", "fork.knife", "#FF9500"),
            ("restaur", "fork.knife", "#FF9500"),
            ("super", "cart.fill", "#FF9500"),
            ("gasolina", "fuelpump.fill", "#FF3B30"),
            ("coche", "car.fill", "#4F8EF7"),
            ("auto", "car.fill", "#4F8EF7"),
            ("transporte", "bus.fill", "#4F8EF7"),
            ("entretenimiento", "ticket.fill", "#FF2D55"),
            ("ocio", "gamecontroller.fill", "#FF2D55"),
            ("viaje", "airplane", "#5AC8FA"),
            ("casa", "house.fill", "#AF52DE"),
            ("fitness", "dumbbell.fill", "#7CB518"),
            ("gym", "dumbbell.fill", "#7CB518"),
            ("salud", "cross.case.fill", "#FF3B30"),
            ("salari", "banknote.fill", "#34C759"),
            ("salary", "banknote.fill", "#34C759"),
            ("sueldo", "banknote.fill", "#34C759"),
            ("nomina", "banknote.fill", "#34C759"),
            ("apartado", "building.columns.fill", "#A020A0"),
            ("ahorro", "building.columns.fill", "#A020A0"),
            ("deposit", "arrow.down.circle.fill", "#00A699"),
            ("trabajo", "briefcase.fill", "#8E6E53"),
            ("tonter", "face.smiling.fill", "#FFCC00"),
            ("educa", "book.fill", "#00A699"),
            ("servicio", "bolt.fill", "#FFCC00")
        ]
        for t in table where n.contains(t.0) {
            return (t.1, t.2)
        }
        return (isIncome ? "plus.circle.fill" : "tag.fill", appPalette[index % appPalette.count])
    }

    private static func dupKey(date: Date, signed: Double, desc: String, account: String) -> String {
        let day = Int(Calendar.current.startOfDay(for: date).timeIntervalSince1970)
        let cents = Int((signed * 100).rounded())
        return "\(day)|\(cents)|\(normKey(desc))|\(normKey(account))"
    }

    static func run(_ p: ParsedImport,
                    choices: [String: AccountChoice],
                    skipDuplicates: Bool,
                    context: ModelContext) -> ImportResult {
        var result = ImportResult()
        let existingAccounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let existingCats = (try? context.fetch(FetchDescriptor<Category>())) ?? []

        // Cuentas
        var accByName: [String: Account] = [:]
        for name in p.accountNames {
            if case .existing(let id)? = choices[name],
               let a = existingAccounts.first(where: { $0.persistentModelID == id }) {
                accByName[name] = a
            } else {
                let color = appPalette[(existingAccounts.count + result.newAccounts) % appPalette.count]
                let a = Account(name: name, colorHex: color)
                context.insert(a)
                accByName[name] = a
                result.newAccounts += 1
            }
        }

        // Categorías (por nombre y tipo)
        var catByKey: [String: Category] = [:]
        for c in existingCats {
            catByKey[normKey(c.name) + (c.isIncome ? "+" : "-")] = c
        }

        // Movimientos que ya existen
        var existing: [String: Int] = [:]
        if skipDuplicates {
            let all = (try? context.fetch(FetchDescriptor<Movement>())) ?? []
            for m in all where m.kind != .transfer {
                let signed = m.kind == .expense ? -m.amount : m.amount
                let k = dupKey(date: m.date, signed: signed, desc: m.note, account: m.account?.name ?? "")
                existing[k, default: 0] += 1
            }
        }

        for r in p.rows {
            guard let acc = accByName[r.account] else { continue }
            let isIncome = r.amount > 0

            if skipDuplicates {
                let k = dupKey(date: r.date, signed: r.amount, desc: r.desc, account: acc.name)
                if let n = existing[k], n > 0 {
                    existing[k] = n - 1
                    result.duplicates += 1
                    continue
                }
            }

            var category: Category?
            if !r.category.isEmpty {
                let key = normKey(r.category) + (isIncome ? "+" : "-")
                if let c = catByKey[key] {
                    category = c
                } else {
                    let st = categoryStyle(r.category, isIncome: isIncome,
                                           index: existingCats.count + result.newCategories)
                    let c = Category(name: r.category, icon: st.0, colorHex: st.1, isIncome: isIncome)
                    context.insert(c)
                    catByKey[key] = c
                    category = c
                    result.newCategories += 1
                }
            }

            if let c = category, !r.subcategory.isEmpty, !c.subcategories.contains(r.subcategory) {
                c.subcategories.append(r.subcategory)
            }

            context.insert(Movement(amount: abs(r.amount),
                                    kind: isIncome ? .income : .expense,
                                    date: r.date,
                                    note: r.desc,
                                    account: acc,
                                    category: category,
                                    subcategory: r.subcategory,
                                    observations: r.observations,
                                    tags: r.tags))
            result.inserted += 1
        }
        try? context.save()
        return result
    }
}

// MARK: - Pantalla de vista previa

struct ImportSheet: View {
    let parsed: ParsedImport
    let fileName: String
    var onDone: (String) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @State private var choices: [String: AccountChoice] = [:]
    @State private var skipDuplicates = true
    @State private var prepared = false

    private func binding(_ name: String) -> Binding<AccountChoice> {
        Binding(get: { choices[name] ?? .new }, set: { choices[name] = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Archivo") {
                    LabeledContent("Nombre", value: fileName)
                    LabeledContent("Movimientos", value: "\(parsed.rows.count)")
                    if let a = parsed.firstDate, let b = parsed.lastDate {
                        LabeledContent("Periodo", value: "\(Fmt.short.string(from: a)) – \(Fmt.short.string(from: b))")
                    }
                    LabeledContent("Ingresos") { Text(parsed.totalIncome.money).foregroundStyle(Theme.income) }
                    LabeledContent("Gastos") { Text(parsed.totalExpense.money).foregroundStyle(Theme.expense) }
                    if parsed.skipped > 0 {
                        LabeledContent("Filas ignoradas", value: "\(parsed.skipped)")
                    }
                }

                Section {
                    ForEach(parsed.accountNames, id: \.self) { name in
                        Picker(name, selection: binding(name)) {
                            Text("Crear cuenta nueva").tag(AccountChoice.new)
                            ForEach(accounts) { a in
                                Text("Usar «\(a.name)»").tag(AccountChoice.existing(a.persistentModelID))
                            }
                        }
                    }
                } header: {
                    Text("Cuentas del archivo")
                } footer: {
                    Text("Las categorías que no existan se crean solas. Si una cuenta es nueva, ajusta su saldo inicial después para que coincida con tu saldo real.")
                }

                Section {
                    Toggle("Omitir los que ya existen", isOn: $skipDuplicates)
                } footer: {
                    Text("Compara fecha, monto, descripción y cuenta. Así puedes volver a importar el mismo archivo sin duplicar.")
                }

                Section {
                    Button("Importar \(parsed.rows.count) movimientos") { runImport() }
                        .bold()
                }
            }
            .navigationTitle("Importar movimientos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .onAppear {
                guard !prepared else { return }
                prepared = true
                for name in parsed.accountNames {
                    if let a = accounts.first(where: { normKey($0.name) == normKey(name) }) {
                        choices[name] = .existing(a.persistentModelID)
                    } else {
                        choices[name] = .new
                    }
                }
            }
        }
    }

    private func runImport() {
        let r = ImportRunner.run(parsed, choices: choices, skipDuplicates: skipDuplicates, context: context)
        var msg = "Se importaron \(r.inserted) movimientos."
        if r.duplicates > 0 { msg += " Se omitieron \(r.duplicates) que ya existían." }
        if r.newAccounts > 0 { msg += " Cuentas nuevas: \(r.newAccounts)." }
        if r.newCategories > 0 { msg += " Categorías nuevas: \(r.newCategories)." }
        dismiss()
        onDone(msg)
    }
}
