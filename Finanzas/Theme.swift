import SwiftUI

enum Theme {
    static let purple = Color(hex: "#6A1BDB")
    static let expense = Color(hex: "#F2453D")
    static let expenseDark = Color(hex: "#C3372F")
    static let income = Color(hex: "#3FA34D")
    static let incomeDark = Color(hex: "#2D7F3A")
    static let transfer = Color(hex: "#2F7BF5")
    static let transferDark = Color(hex: "#2259B8")

    static func color(_ k: TxKind) -> Color {
        switch k {
        case .expense: return expense
        case .income: return income
        case .transfer: return transfer
        }
    }

    static func dark(_ k: TxKind) -> Color {
        switch k {
        case .expense: return expenseDark
        case .income: return incomeDark
        case .transfer: return transferDark
        }
    }
}

enum Fmt {
    static let monthName: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "LLLL"
        return f
    }()

    static let dayName: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "EEEE, d"
        return f
    }()

    static let dayShort: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "d MMM"
        return f
    }()

    static let dayLong: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "EEEE, d MMM yyyy"
        return f
    }()

    static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = "d MMM yyyy"
        return f
    }()
}

func monthTitle(_ d: Date) -> String {
    var s = Fmt.monthName.string(from: d).capitalized
    let y = Calendar.current.component(.year, from: d)
    if y != Calendar.current.component(.year, from: Date()) { s += " \(y)" }
    return s
}

func dayTitle(_ d: Date, withMonth: Bool = false) -> String {
    let cal = Calendar.current
    if cal.isDateInToday(d) { return "Hoy" }
    if cal.isDateInYesterday(d) { return "Ayer" }
    if withMonth { return Fmt.dayLong.string(from: d).capitalized }
    return Fmt.dayName.string(from: d).capitalized
}

struct HeaderPill: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.headline)
            Image(systemName: "chevron.down").font(.caption.bold())
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.black.opacity(0.22)))
    }
}

struct IconBubble: View {
    let icon: String
    let color: Color
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().fill(color)
            Image(systemName: icon)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct MonthNavigator: View {
    @Binding var month: Date

    private func shift(_ n: Int) {
        month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month
    }

    var body: some View {
        HStack {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").font(.title3).frame(width: 40, height: 32)
            }
            Spacer()
            Text(monthTitle(month)).font(.headline)
            Spacer()
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").font(.title3).frame(width: 40, height: 32)
            }
        }
        .foregroundStyle(.white)
    }
}

/// Pantalla con cabecera de color y hoja blanca con esquinas redondeadas.
struct SheetScreen<Header: View, Content: View>: View {
    let color: Color
    let header: Header
    let content: Content

    init(color: Color,
         @ViewBuilder header: () -> Header,
         @ViewBuilder content: () -> Content) {
        self.color = color
        self.header = header()
        self.content = content()
    }

    var body: some View {
        ZStack {
            color.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32))
                    .background(
                        UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
                            .fill(Color(.systemBackground))
                            .ignoresSafeArea(edges: .bottom)
                    )
            }
        }
        .toolbarBackground(color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

extension View {
    func whiteCard() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }

    func card() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }
}
