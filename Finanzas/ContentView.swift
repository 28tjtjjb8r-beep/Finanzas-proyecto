import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @AppStorage("currencyCode") private var currencyCode = "MXN"

    var body: some View {
        TabView {
            SummaryView()
                .tabItem { Label("Resumen", systemImage: "chart.pie.fill") }
            MovementsView()
                .tabItem { Label("Movimientos", systemImage: "list.bullet") }
            AccountsView()
                .tabItem { Label("Cuentas", systemImage: "creditcard.fill") }
            BudgetsView()
                .tabItem { Label("Presupuestos", systemImage: "target") }
            MoreView()
                .tabItem { Label("Más", systemImage: "ellipsis") }
        }
        .id(currencyCode)
        .task {
            seedIfNeeded(context)
            processRecurring(context)
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { processRecurring(context) }
        }
    }
}

struct MoreView: View {
    var body: some View {
        NavigationStack {
            List {
                NavigationLink { RecurringView() } label: {
                    Label("Recurrentes", systemImage: "repeat")
                }
                NavigationLink { CategoriesView() } label: {
                    Label("Categorías", systemImage: "tag.fill")
                }
                NavigationLink { DataView() } label: {
                    Label("Datos y ajustes", systemImage: "gearshape.fill")
                }
            }
            .navigationTitle("Más")
        }
    }
}
