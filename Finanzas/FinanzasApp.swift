import SwiftUI
import SwiftData

@main
struct FinanzasApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Account.self, Category.self, Movement.self, Budget.self, Recurring.self])
    }
}
