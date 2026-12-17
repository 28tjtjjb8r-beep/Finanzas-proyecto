import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case home, moves, budgets, more
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @AppStorage("currencyCode") private var currencyCode = "MXN"

    @State private var tab: AppTab = .home
    @State private var month = Date().startOfMonth
    @State private var showAdd = false

    var body: some View {
        Group {
            switch tab {
            case .home: HomeView(month: $month)
            case .moves: MovementsView(month: $month)
            case .budgets: BudgetsView(month: $month)
            case .more: MoreView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(selection: $tab) { showAdd = true }
        }
        .fullScreenCover(isPresented: $showAdd) { MovementForm() }
        .id(currencyCode)
        .task {
            seedIfNeeded(context)
            syncSubcategories(context)
            materializeSeries(context)
            AutoBackup.runIfDue(context)
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active {
                materializeSeries(context)
            } else if newPhase == .background {
                AutoBackup.runIfDue(context)
            }
        }
    }
}

struct FloatingTabBar: View {
    @Binding var selection: AppTab
    var onAdd: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.home, "Principal", "house")
            item(.moves, "Transacciones", "list.bullet")
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(Circle().fill(Theme.purple))
                    .shadow(color: Theme.purple.opacity(0.4), radius: 8, y: 4)
            }
            .offset(y: -14)
            .frame(maxWidth: .infinity)
            item(.budgets, "Presupuesto", "flag")
            item(.more, "Más", "ellipsis")
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .background {
            Rectangle()
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 8, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        let selected = selection == tab
        return Button { selection = tab } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 20))
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? Theme.purple : Color.primary)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(selected ? Color(.systemGray5) : Color.clear))
        }
        .buttonStyle(.plain)
    }
}

struct MoreView: View {
    var body: some View {
        NavigationStack {
            SheetScreen(color: Theme.purple) {
                Spacer().frame(height: 4)
            } content: {
                ScrollView {
                    VStack(spacing: 12) {
                        link("Cuentas", "creditcard.fill", .blue) { AccountsView() }
                        link("Repetidos", "repeat", .orange) { RecurringView() }
                        link("Saldo por fecha", "calendar.badge.clock", .purple) { AdjustBalanceView() }
                        link("Categorías", "tag.fill", .green) { CategoriesView() }
                        link("Datos y ajustes", "gearshape.fill", .gray) { DataView() }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Más")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func link<D: View>(_ title: String, _ icon: String, _ color: Color,
                               @ViewBuilder destination: () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 14) {
                IconBubble(icon: icon, color: color, size: 40)
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}
