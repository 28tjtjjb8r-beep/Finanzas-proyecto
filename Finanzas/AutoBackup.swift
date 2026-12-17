import SwiftUI
import SwiftData
import UIKit
import Security
import UniformTypeIdentifiers

// MARK: - Llavero (contraseña del NAS)

enum Keychain {
    private static let service = "Finanzas"

    static func set(_ value: String, account: String) -> Bool {
        delete(account: account)
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - WebDAV (Synology NAS)

final class NASTrustDelegate: NSObject, URLSessionDelegate {
    let host: String

    init(host: String) { self.host = host }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == host,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

enum WebDAV {
    static func folderURL(_ base: String) -> URL? {
        var s = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        if !s.hasSuffix("/") { s += "/" }
        return URL(string: s)
    }

    private static func session(for url: URL, trustSelfSigned: Bool) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 120
        if trustSelfSigned, let host = url.host {
            return URLSession(configuration: config, delegate: NASTrustDelegate(host: host), delegateQueue: nil)
        }
        return URLSession(configuration: config)
    }

    private static func request(_ url: URL, method: String, user: String, password: String) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        let token = Data("\(user):\(password)".utf8).base64EncodedString()
        r.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        return r
    }

    private static func describe(_ code: Int) -> String {
        switch code {
        case 401: return "usuario o contraseña incorrectos (401)"
        case 403: return "sin permiso para esa carpeta (403)"
        case 404, 409: return "la carpeta no existe (\(code))"
        default: return "el NAS respondió \(code)"
        }
    }

    /// Devuelve nil si salió bien, o el texto del error.
    static func upload(_ data: Data, name: String, base: String, user: String, password: String,
                       trustSelfSigned: Bool) async -> String? {
        guard let folder = folderURL(base) else { return "falta la dirección del NAS" }
        let target = folder.appendingPathComponent(name)
        let s = session(for: target, trustSelfSigned: trustSelfSigned)
        var r = request(target, method: "PUT", user: user, password: password)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (_, resp) = try await s.upload(for: r, from: data)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return (200...299).contains(code) ? nil : describe(code)
        } catch {
            return error.localizedDescription
        }
    }

    static func test(base: String, user: String, password: String, trustSelfSigned: Bool) async -> String? {
        guard let folder = folderURL(base) else { return "falta la dirección del NAS" }
        let s = session(for: folder, trustSelfSigned: trustSelfSigned)
        var r = request(folder, method: "PROPFIND", user: user, password: password)
        r.setValue("0", forHTTPHeaderField: "Depth")
        do {
            let (_, resp) = try await s.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return (200...299).contains(code) ? nil : describe(code)
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Respaldo automático

final class BackgroundTaskBox {
    var id: UIBackgroundTaskIdentifier = .invalid
}

enum AutoBackup {
    static let enabledKey = "autoBackupEnabled"
    static let freqKey = "autoBackupFreq"          // 0 = al cerrar la app, 1 = diario, 2 = semanal
    static let lastKey = "autoBackupLast"
    static let statusKey = "autoBackupStatus"
    static let folderKey = "autoBackupFolderBookmark"
    static let folderNameKey = "autoBackupFolderName"
    static let davURLKey = "autoBackupDavURL"
    static let davUserKey = "autoBackupDavUser"
    static let davTrustKey = "autoBackupDavTrust"
    static let davPasswordAccount = "nas-webdav"
    static let keepCount = 30

    private static var defaults: UserDefaults { UserDefaults.standard }
    @MainActor private static var running = false

    static var hasFolder: Bool { defaults.data(forKey: folderKey) != nil }
    static var hasNAS: Bool {
        !(defaults.string(forKey: davURLKey) ?? "").isEmpty && !(defaults.string(forKey: davUserKey) ?? "").isEmpty
    }

    static func isDue() -> Bool {
        let last = defaults.double(forKey: lastKey)
        if last == 0 { return true }
        let lastDate = Date(timeIntervalSince1970: last)
        switch defaults.integer(forKey: freqKey) {
        case 1: return !Calendar.current.isDateInToday(lastDate)
        case 2: return Date().timeIntervalSince(lastDate) >= 7 * 86_400
        default: return Date().timeIntervalSince(lastDate) >= 60
        }
    }

    static func fileName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "finanzas-respaldo-\(f.string(from: Date())).json"
    }

    /// Guarda la carpeta elegida en Archivos (Synology Drive, Dropbox, Google Drive, iCloud…).
    static func saveFolder(_ url: URL) -> String? {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: folderKey)
            defaults.set(url.lastPathComponent, forKey: folderNameKey)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func removeFolder() {
        defaults.removeObject(forKey: folderKey)
        defaults.removeObject(forKey: folderNameKey)
    }

    /// Escribe en la carpeta elegida. Devuelve nil si salió bien.
    static func writeToFolder(_ data: Data, name: String) -> String? {
        guard let bookmark = defaults.data(forKey: folderKey) else { return "no hay carpeta elegida" }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                                    bookmarkDataIsStale: &stale) else {
            return "no se pudo abrir la carpeta; elígela de nuevo"
        }
        let ok = folder.startAccessingSecurityScopedResource()
        defer { if ok { folder.stopAccessingSecurityScopedResource() } }
        if stale, let fresh = try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(fresh, forKey: folderKey)
        }

        let target = folder.appendingPathComponent(name)
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordError) { url in
            do {
                try data.write(to: url)
            } catch {
                writeError = error
            }
        }
        if let e = coordError ?? (writeError as NSError?) { return e.localizedDescription }

        // Conserva solo los últimos respaldos.
        if let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let backups = files
                .filter { $0.lastPathComponent.hasPrefix("finanzas-respaldo-") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in backups.dropFirst(keepCount) {
                try? FileManager.default.removeItem(at: old)
            }
        }
        return nil
    }

    /// Hace el respaldo en todos los destinos configurados y devuelve el resumen.
    @MainActor @discardableResult
    static func run(_ context: ModelContext) async -> String {
        if running { return "Ya hay un respaldo en curso." }
        running = true
        defer { running = false }

        guard hasFolder || hasNAS else {
            let msg = "Elige al menos un destino."
            defaults.set(msg, forKey: statusKey)
            return msg
        }
        let data: Data
        do {
            data = try BackupIO.jsonData(context)
        } catch {
            let msg = "No se pudo preparar el respaldo: \(error.localizedDescription)"
            defaults.set(msg, forKey: statusKey)
            return msg
        }
        let name = fileName()
        var parts: [String] = []
        var anyOK = false

        if hasFolder {
            if let err = writeToFolder(data, name: name) {
                parts.append("Carpeta ✗ \(err)")
            } else {
                parts.append("Carpeta ✓")
                anyOK = true
            }
        }
        if hasNAS {
            let url = defaults.string(forKey: davURLKey) ?? ""
            let user = defaults.string(forKey: davUserKey) ?? ""
            let pass = Keychain.get(account: davPasswordAccount) ?? ""
            let trust = defaults.bool(forKey: davTrustKey)
            if let err = await WebDAV.upload(data, name: name, base: url, user: user, password: pass,
                                             trustSelfSigned: trust) {
                parts.append("NAS ✗ \(err)")
            } else {
                parts.append("NAS ✓")
                anyOK = true
            }
        }

        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "d MMM yyyy, HH:mm"
        let summary = "\(f.string(from: Date())) · " + parts.joined(separator: " · ")
        defaults.set(summary, forKey: statusKey)
        if anyOK { defaults.set(Date().timeIntervalSince1970, forKey: lastKey) }
        return summary
    }

    /// Se llama al cerrar o abrir la app. Pide tiempo extra a iOS para terminar.
    @MainActor
    static func runIfDue(_ context: ModelContext) {
        guard defaults.bool(forKey: enabledKey), hasFolder || hasNAS, isDue(), !running else { return }
        let box = BackgroundTaskBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "Respaldo") {
            if box.id != .invalid {
                UIApplication.shared.endBackgroundTask(box.id)
                box.id = .invalid
            }
        }
        Task { @MainActor in
            await run(context)
            if box.id != .invalid {
                UIApplication.shared.endBackgroundTask(box.id)
                box.id = .invalid
            }
        }
    }
}

// MARK: - Pantalla de configuración

struct AutoBackupView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AutoBackup.enabledKey) private var enabled = false
    @AppStorage(AutoBackup.freqKey) private var freq = 1
    @AppStorage(AutoBackup.statusKey) private var status = ""
    @AppStorage(AutoBackup.folderNameKey) private var folderName = ""
    @AppStorage(AutoBackup.davURLKey) private var davURL = ""
    @AppStorage(AutoBackup.davUserKey) private var davUser = ""
    @AppStorage(AutoBackup.davTrustKey) private var davTrust = false

    @State private var password = ""
    @State private var showFolderPicker = false
    @State private var working = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("Respaldo automático", isOn: $enabled)
                Picker("Frecuencia", selection: $freq) {
                    Text("Cada vez que cierro la app").tag(0)
                    Text("Una vez al día").tag(1)
                    Text("Una vez a la semana").tag(2)
                }
            } footer: {
                Text("El respaldo se hace al cerrar o abrir la app. Se guarda un archivo por día y se conservan los últimos \(AutoBackup.keepCount) en la carpeta.")
            }

            Section {
                if folderName.isEmpty {
                    Button("Elegir carpeta") { showFolderPicker = true }
                } else {
                    LabeledContent("Carpeta", value: folderName)
                    Button("Cambiar carpeta") { showFolderPicker = true }
                    Button("Quitar carpeta", role: .destructive) {
                        AutoBackup.removeFolder()
                        folderName = ""
                    }
                }
            } header: {
                Text("Carpeta en Archivos")
            } footer: {
                Text("Funciona con Synology Drive, Dropbox, Google Drive o iCloud Drive si tienes su app instalada y activada en Archivos (Archivos → Explorar → ⋯ → Editar).")
            }

            Section {
                TextField("https://mi-nas.synology.me:5006/home/Finanzas", text: $davURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Usuario", text: $davUser)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Contraseña", text: $password)
                Toggle("Aceptar el certificado propio del NAS", isOn: $davTrust)
                Button("Guardar y probar conexión") { saveAndTestNAS() }
                    .disabled(working || davURL.isEmpty || davUser.isEmpty)
            } header: {
                Text("Synology NAS (WebDAV)")
            } footer: {
                Text("En el NAS instala «WebDAV Server» desde el Centro de paquetes, activa HTTPS (puerto 5006) y crea la carpeta. Fuera de casa necesitas acceso externo (DDNS o VPN); QuickConnect no sirve para WebDAV. Activa «certificado propio» solo si tu NAS usa el certificado de fábrica.")
            }

            Section {
                Button {
                    working = true
                    Task {
                        let r = await AutoBackup.run(context)
                        working = false
                        message = r
                    }
                } label: {
                    HStack {
                        Text("Respaldar ahora")
                        if working {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(working)
                if !status.isEmpty {
                    Text("Último intento: \(status)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Respaldo automático")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if password.isEmpty {
                password = Keychain.get(account: AutoBackup.davPasswordAccount) ?? ""
            }
        }
        .sheet(isPresented: $showFolderPicker) {
            DocumentPicker(types: [.folder], asCopy: false,
                           onPick: { url in
                               showFolderPicker = false
                               if let err = AutoBackup.saveFolder(url) {
                                   message = "No se pudo usar esa carpeta: \(err)"
                               } else {
                                   folderName = url.lastPathComponent
                               }
                           },
                           onCancel: { showFolderPicker = false })
        }
        .alert("Respaldo",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func saveAndTestNAS() {
        if !password.isEmpty, !Keychain.set(password, account: AutoBackup.davPasswordAccount) {
            message = "No se pudo guardar la contraseña en el llavero del iPhone."
            return
        }
        working = true
        let url = davURL
        let user = davUser
        let pass = password
        let trust = davTrust
        Task {
            let err = await WebDAV.test(base: url, user: user, password: pass, trustSelfSigned: trust)
            working = false
            message = err.map { "No se pudo conectar: \($0)" } ?? "Conexión correcta con el NAS."
        }
    }
}
