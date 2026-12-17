import SwiftUI
import SwiftData
import PhotosUI
import QuickLook
import UIKit

struct Suggestion: Identifiable {
    let id: String
    let note: String
    let category: Category?
    let sub: String
    let account: Account?
}

struct MovementForm: View {
    enum Field: Hashable { case desc, obs }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currencyCode") private var currencyCode = "MXN"
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \Movement.date, order: .reverse) private var history: [Movement]
    @FocusState private var focus: Field?

    let movement: Movement?
    let inSeries: Bool

    @State private var kind: TxKind
    @State private var amountText: String
    @State private var amountBackup = ""
    @State private var editingAmount: Bool
    @State private var date: Date
    @State private var customDate: Bool
    @State private var note: String
    @State private var subcategory: String
    @State private var account: Account?
    @State private var toAccount: Account?
    @State private var category: Category?
    @State private var done: Bool
    @State private var ignored: Bool
    @State private var observations: String
    @State private var tagList: [String]
    @State private var repeatOn = false
    @State private var repeatCount = 0
    @State private var frequency: Frequency = .monthly
    @State private var attachmentName: String
    @State private var attachmentData: Data?

    @State private var showCategory = false
    @State private var showTags = false
    @State private var showFilePicker = false
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var previewURL: URL?
    @State private var showDeleteDialog = false
    @State private var errorText: String?

    init(movement: Movement? = nil) {
        self.movement = movement
        self.inSeries = !(movement?.seriesID ?? "").isEmpty
        let cal = Calendar.current
        _kind = State(initialValue: movement?.kind ?? .expense)
        _amountText = State(initialValue: movement.map { plainAmount($0.amount) } ?? "")
        _editingAmount = State(initialValue: movement == nil)
        _date = State(initialValue: movement?.date ?? Date())
        _customDate = State(initialValue: movement.map { !(cal.isDateInToday($0.date) || cal.isDateInYesterday($0.date)) } ?? false)
        _note = State(initialValue: movement?.note ?? "")
        _subcategory = State(initialValue: movement?.subcategory ?? "")
        _account = State(initialValue: movement?.account)
        _toAccount = State(initialValue: movement?.toAccount)
        _category = State(initialValue: movement?.category)
        _done = State(initialValue: movement?.done ?? true)
        _ignored = State(initialValue: movement?.ignored ?? false)
        _observations = State(initialValue: movement?.observations ?? "")
        _tagList = State(initialValue: movement?.tagList ?? [])
        _attachmentName = State(initialValue: movement?.attachmentName ?? "")
        _attachmentData = State(initialValue: movement?.attachmentData)
    }

    // MARK: Cálculos

    private var amount: Double? {
        var t = amountText
        while let l = t.last, "+-*/.".contains(l) { t.removeLast() }
        let v: Double?
        if ExprEval.hasOperator(t) {
            v = ExprEval.evaluate(t)
        } else {
            v = parseAmount(t)
        }
        guard let x = v, x > 0 else { return nil }
        return round2(x)
    }

    private var canSave: Bool {
        guard amount != nil, account != nil else { return false }
        if kind == .transfer {
            guard let t = toAccount else { return false }
            return t.persistentModelID != account?.persistentModelID
        }
        return true
    }

    private var valueLabel: String {
        switch kind {
        case .expense: return "Valor del gasto"
        case .income: return "Valor del ingreso"
        case .transfer: return "Valor de la transferencia"
        }
    }

    private var currencySymbol: String {
        let s = Double(0).formatted(.currency(code: currencyCode))
        return s.filter { !$0.isNumber && $0 != "." && $0 != "," && !$0.isWhitespace }
    }

    private var amountDisplay: String {
        amountText.isEmpty ? "0.00" : ExprEval.pretty(amountText)
    }

    private var suggestions: [Suggestion] {
        let q = normKey(note)
        guard focus == .desc, q.count >= 2 else { return [] }
        var seen = Set<String>()
        var out: [Suggestion] = []
        for m in history {
            if m.note.isEmpty || m.kind != kind { continue }
            let k = normKey(m.note)
            if !k.contains(q) { continue }
            let key = k + "|" + (m.category?.name ?? "") + "|" + m.subcategory + "|" + (m.account?.name ?? "")
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(Suggestion(id: key, note: m.note, category: m.category,
                                  sub: m.subcategory, account: m.account))
            if out.count >= 5 { break }
        }
        return out
    }

    // MARK: Cuerpo

    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.color(kind)) {
                header
            } content: {
                formRows
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Text("Cancelar")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(Capsule().fill(Color.white.opacity(0.28)))
                        }
                        Menu {
                            ForEach(TxKind.allCases, id: \.self) { k in
                                Button(k.label) { kind = k }
                            }
                        } label: {
                            HeaderPill(text: kind.label)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .onAppear {
                if account == nil {
                    account = accounts.first(where: { $0.includeInTotal }) ?? accounts.first
                }
            }
            .onChange(of: focus) { _, f in
                if f != nil { editingAmount = false }
            }
            .onChange(of: kind) { _, newKind in
                category = nil
                subcategory = ""
                if newKind == .transfer && toAccount == nil {
                    toAccount = accounts.first { $0.persistentModelID != account?.persistentModelID }
                }
            }
            .onChange(of: photoItem) { _, item in loadPhoto(item) }
            .sheet(isPresented: $showCategory) {
                CategoryPickerSheet(isIncome: kind == .income,
                                    category: $category,
                                    subcategory: $subcategory)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showTags) {
                TagsSheet(tags: $tagList)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showFilePicker) {
                DocumentPicker(types: [.item],
                               onPick: { url in pickedFile(url) },
                               onCancel: { showFilePicker = false })
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .quickLookPreview($previewURL)
            .alert("Aviso",
                   isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorText ?? "")
            }
            .confirmationDialog("Movimiento repetido",
                                isPresented: $showDeleteDialog,
                                titleVisibility: .visible) {
                Button("Solo este", role: .destructive) { deleteOnlyThis() }
                Button("Este y los siguientes", role: .destructive) { deleteThisAndFollowing() }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if editingAmount {
            CalcKeypad(text: $amountText,
                       accent: Theme.dark(kind),
                       onCancel: {
                           amountText = amountBackup
                           editingAmount = false
                       },
                       onDone: { finishAmount() })
        } else {
            saveButton
        }
    }

    // MARK: Cabecera con el monto

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(valueLabel)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(currencySymbol)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(amountDisplay)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(amountText.isEmpty ? Color.white.opacity(0.55) : Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 8)
                Text(currencyCode)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
            if ExprEval.hasOperator(amountText), let r = ExprEval.evaluate(amountText) {
                Text("= " + round2(r).money)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { openKeypad() }
    }

    private func openKeypad() {
        focus = nil
        amountBackup = amountText
        editingAmount = true
    }

    private func finishAmount() {
        var t = amountText
        while let l = t.last, "+-*/.".contains(l) { t.removeLast() }
        if ExprEval.hasOperator(t), let r = ExprEval.evaluate(t) {
            t = plainAmount(round2(r))
        }
        amountText = t
        editingAmount = false
    }

    // MARK: Filas

    private func row<C: View>(_ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(.primary)
            content()
        }
        .frame(minHeight: 58)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .background(Capsule().fill(selected ? Theme.dark(kind) : Color(.systemGray6)))
        }
        .buttonStyle(.plain)
    }

    private func selectionChip(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).foregroundStyle(.primary).lineLimit(1)
        }
        .font(.body)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .overlay(Capsule().stroke(color, lineWidth: 1.5))
    }

    private var doneRow: some View {
        row("checkmark.circle") {
            Toggle(isOn: $done) { Text("Realizado") }
                .tint(Theme.dark(kind))
        }
    }

    private var dateRow: some View {
        row("calendar") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    chip("Hoy", selected: !customDate && Calendar.current.isDateInToday(date)) {
                        date = Date()
                        customDate = false
                    }
                    chip("Ayer", selected: !customDate && Calendar.current.isDateInYesterday(date)) {
                        date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                        customDate = false
                    }
                    chip("Otros", selected: customDate) { customDate = true }
                    Spacer(minLength: 0)
                }
                if customDate {
                    DatePicker("", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var descRow: some View {
        row("pencil") {
            TextField("Descripción", text: $note)
                .focused($focus, equals: .desc)
        }
    }

    private func suggestionRow(_ s: Suggestion) -> some View {
        let color = s.category.map { Color(hex: $0.colorHex) } ?? Color.gray
        let icon = s.category?.icon ?? "questionmark"
        return HStack(spacing: 12) {
            IconBubble(icon: icon, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.note).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                Text(categoryLabel(s.category, s.sub) + " | " + (s.account?.name ?? "?"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var suggestionsView: some View {
        VStack(spacing: 0) {
            ForEach(suggestions) { s in
                Button { apply(s) } label: { suggestionRow(s) }
                    .buttonStyle(.plain)
                Divider()
            }
        }
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .padding(.vertical, 8)
    }

    private func apply(_ s: Suggestion) {
        note = s.note
        if kind != .transfer {
            category = s.category
            subcategory = s.sub
        }
        if let a = s.account { account = a }
        focus = nil
    }

    private var categoryRow: some View {
        row("bookmark") {
            Button { showCategory = true } label: {
                HStack {
                    selectionChip(icon: category?.icon ?? "questionmark.circle",
                                  text: category == nil ? "Sin categoría" : categoryLabel(category, subcategory),
                                  color: category.map { Color(hex: $0.colorHex) } ?? Color.gray)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func accountRow(_ icon: String, _ label: String?, _ selection: Binding<Account?>) -> some View {
        row(icon) {
            Menu {
                ForEach(accounts) { a in
                    Button { selection.wrappedValue = a } label: { Text(a.name) }
                }
            } label: {
                HStack {
                    if let label = label {
                        Text(label)
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .leading)
                    }
                    selectionChip(icon: "creditcard.fill",
                                  text: selection.wrappedValue?.name ?? "Elegir cuenta",
                                  color: selection.wrappedValue.map { Color(hex: $0.colorHex) } ?? Color.gray)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
    }

    // Adjunto

    private var attachmentRow: some View {
        row("photo") {
            if attachmentName.isEmpty {
                Menu {
                    Button { showPhotos = true } label: { Label("Foto de la galería", systemImage: "photo") }
                    Button { showFilePicker = true } label: { Label("Archivo", systemImage: "doc") }
                } label: {
                    HStack {
                        Text("Adjuntar archivo").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "icloud.and.arrow.up").foregroundStyle(Theme.color(kind))
                    }
                }
            } else {
                Button { previewAttachment() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "paperclip")
                        Text(attachmentName).lineLimit(1).foregroundStyle(.primary)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
                Button {
                    attachmentName = ""
                    attachmentData = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // Repetición

    private var repeatSection: some View {
        VStack(spacing: 0) {
            row("arrow.triangle.2.circlepath") {
                Toggle(isOn: $repeatOn) { Text("Repetido") }
                    .tint(Theme.dark(kind))
            }
            if repeatOn {
                row("number") {
                    Text("Cantidad")
                    Spacer()
                    HStack(spacing: 6) {
                        Button { repeatCount = max(0, repeatCount - 1) } label: {
                            Image(systemName: "chevron.down")
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Color(.systemGray6)))
                        }
                        .disabled(repeatCount == 0)
                        Text(repeatCount == 0 ? "Indefinido" : "\(repeatCount)")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 86)
                        Button { repeatCount = min(400, repeatCount + 1) } label: {
                            Image(systemName: "chevron.up")
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(Color(.systemGray6)))
                        }
                    }
                    .buttonStyle(.plain)
                }
                row("clock.arrow.circlepath") {
                    Text("Período")
                    Spacer()
                    Menu {
                        ForEach(Frequency.selectable, id: \.self) { f in
                            Button(f.label) { frequency = f }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(frequency.label)
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .foregroundStyle(Theme.dark(kind))
                    }
                }
                Text(repeatFooter)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
        }
    }

    private var repeatFooter: String {
        var s = repeatCount == 0
            ? "Se repetirá sin fin."
            : "Este movimiento más \(max(repeatCount - 1, 0)) repeticiones."
        s += " Las siguientes quedan como pendientes en su fecha."
        if frequency == .monthly {
            s += " Si un mes es más corto se usa su último día y luego se vuelve al día original."
        }
        return s
    }

    private var observationsRow: some View {
        row("text.alignleft") {
            TextField("Observaciones", text: $observations, axis: .vertical)
                .lineLimit(1...4)
                .focused($focus, equals: .obs)
        }
    }

    private var tagsRow: some View {
        row("tag") {
            Button { showTags = true } label: {
                HStack {
                    if tagList.isEmpty {
                        Text("Etiquetas").foregroundStyle(.secondary)
                    } else {
                        Text(tagList.joined(separator: ", ")).foregroundStyle(.primary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var ignoreRow: some View {
        VStack(spacing: 0) {
            row("eye.slash") {
                Toggle(isOn: $ignored) {
                    Text(kind == .income ? "Ignorar ingreso" : "Ignorar gasto")
                }
                .tint(Theme.dark(kind))
            }
            if ignored {
                Text("No cuenta en los totales del mes, las gráficas ni los presupuestos. El saldo de la cuenta sí se mueve.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
        }
    }

    private var formRows: some View {
        ScrollView {
            VStack(spacing: 0) {
                doneRow
                dateRow
                descRow
                if !suggestions.isEmpty { suggestionsView }
                if kind == .transfer {
                    accountRow("arrow.up.right.circle", "Desde", $account)
                    accountRow("arrow.down.left.circle", "Hacia", $toAccount)
                } else {
                    categoryRow
                    accountRow("creditcard", nil, $account)
                }
                attachmentRow
                if movement == nil {
                    repeatSection
                } else if inSeries {
                    Text("Este movimiento forma parte de una serie repetida. Los cambios se aplican solo a este.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
                observationsRow
                tagsRow
                if kind != .transfer { ignoreRow }

                if movement != nil {
                    Button(role: .destructive) { requestDelete() } label: {
                        Label("Eliminar movimiento", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var saveButton: some View {
        Button { save() } label: {
            Text("Guardar")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Capsule().fill(Theme.dark(kind)))
        }
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.5)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .background(Color(.systemBackground))
    }

    // MARK: Adjuntos

    private func stampString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH-mm"
        return f.string(from: Date())
    }

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item = item else { return }
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            await MainActor.run {
                if let data = data {
                    let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.75) ?? data
                    attachmentData = jpeg
                    attachmentName = "Foto \(stampString()).jpg"
                } else {
                    errorText = "No se pudo cargar la foto."
                }
                photoItem = nil
            }
        }
    }

    private func pickedFile(_ url: URL) {
        showFilePicker = false
        guard let data = try? Data(contentsOf: url) else {
            errorText = "No se pudo leer el archivo."
            return
        }
        if data.count > 25_000_000 {
            errorText = "El archivo pesa más de 25 MB."
            return
        }
        attachmentData = data
        attachmentName = url.lastPathComponent
    }

    private func previewAttachment() {
        guard let d = attachmentData else { return }
        let safe = attachmentName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        do {
            try d.write(to: url, options: .atomic)
            previewURL = url
        } catch {
            errorText = "No se pudo abrir el adjunto."
        }
    }

    // MARK: Guardar / eliminar

    private func save() {
        guard let amt = amount, let acc = account else { return }
        let isTransfer = kind == .transfer
        let sub = isTransfer ? "" : subcategory.trimmingCharacters(in: .whitespaces)
        let cat: Category? = isTransfer ? nil : category
        let dest: Account? = isTransfer ? toAccount : nil
        let tagsString = tagList.joined(separator: ", ")
        let ign = isTransfer ? false : ignored

        if let m = movement {
            m.amount = amt
            m.kind = kind
            m.date = date
            m.note = note
            m.account = acc
            m.toAccount = dest
            m.category = cat
            m.subcategory = sub
            m.done = done
            m.ignored = ign
            m.observations = observations
            m.tags = tagsString
            m.attachmentName = attachmentName
            m.attachmentData = attachmentData
        } else {
            let makeSeries = repeatOn && (repeatCount == 0 || repeatCount > 1)
            let uid = makeSeries ? UUID().uuidString : ""
            let mv = Movement(amount: amt, kind: kind, date: date, note: note,
                              account: acc, toAccount: dest, category: cat, subcategory: sub,
                              done: done, ignored: ign, observations: observations,
                              tags: tagsString, seriesID: uid)
            mv.attachmentName = attachmentName
            mv.attachmentData = attachmentData
            context.insert(mv)

            if makeSeries {
                let r = Recurring(amount: amt, kind: kind, note: note, account: acc,
                                  toAccount: dest, category: cat, subcategory: sub,
                                  frequency: frequency, anchorDate: date,
                                  count: repeatCount, generated: 1, uid: uid)
                r.observations = observations
                r.tags = tagsString
                r.ignored = ign
                context.insert(r)
            }
        }
        try? context.save()
        materializeSeries(context)
        dismiss()
    }

    private func requestDelete() {
        if inSeries {
            showDeleteDialog = true
        } else {
            deleteOnlyThis()
        }
    }

    private func deleteOnlyThis() {
        guard let m = movement else { return }
        context.delete(m)
        try? context.save()
        dismiss()
    }

    private func deleteThisAndFollowing() {
        guard let m = movement else { return }
        let uid = m.seriesID
        let from = m.date
        let all = (try? context.fetch(FetchDescriptor<Movement>())) ?? []
        for x in all where x.seriesID == uid && x.date >= from {
            context.delete(x)
        }
        let recs = (try? context.fetch(FetchDescriptor<Recurring>())) ?? []
        for r in recs where r.uid == uid {
            r.active = false
        }
        try? context.save()
        dismiss()
    }
}
