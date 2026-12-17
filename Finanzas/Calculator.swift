import SwiftUI

func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

enum ExprEval {
    /// Evalúa expresiones como "12.5+3*2". Devuelve nil si no es válida.
    static func evaluate(_ s: String) -> Double? {
        let chars = Array(s.filter { !$0.isWhitespace })
        var i = 0

        func peek() -> Character? { i < chars.count ? chars[i] : nil }

        func number() -> Double? {
            var str = ""
            while let c = peek(), c.isASCII, c.isNumber || c == "." {
                str.append(c)
                i += 1
            }
            return Double(str)
        }

        func factor() -> Double? {
            if peek() == "-" {
                i += 1
                guard let v = factor() else { return nil }
                return -v
            }
            if peek() == "+" {
                i += 1
                return factor()
            }
            return number()
        }

        func term() -> Double? {
            guard var v = factor() else { return nil }
            while let c = peek(), c == "*" || c == "/" {
                i += 1
                guard let r = factor() else { return nil }
                if c == "*" {
                    v *= r
                } else {
                    if r == 0 { return nil }
                    v /= r
                }
            }
            return v
        }

        func expr() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i += 1
                guard let r = term() else { return nil }
                v = (c == "+") ? v + r : v - r
            }
            return v
        }

        guard let v = expr(), i == chars.count, v.isFinite else { return nil }
        return v
    }

    static func pretty(_ s: String) -> String {
        s.replacingOccurrences(of: "*", with: "×")
            .replacingOccurrences(of: "/", with: "÷")
            .replacingOccurrences(of: "-", with: "−")
    }

    static func hasOperator(_ s: String) -> Bool {
        s.dropFirst().contains { "+-*/".contains($0) }
    }
}

/// Teclado numérico con operaciones: dígitos a la izquierda, ÷ × − + = a la derecha
/// y Cancelar / Listo abajo.
struct CalcKeypad: View {
    @Binding var text: String
    var accent: Color
    var onCancel: () -> Void
    var onDone: () -> Void

    private let rows: [[String]] = [["7", "8", "9"], ["4", "5", "6"], ["1", "2", "3"], [".", "0", "⌫"]]
    private struct OpKey: Identifiable {
        let label: String
        let value: String
        var id: String { value }
    }

    private let ops: [OpKey] = [OpKey(label: "÷", value: "/"), OpKey(label: "×", value: "*"),
                                OpKey(label: "−", value: "-"), OpKey(label: "+", value: "+"),
                                OpKey(label: "=", value: "=")]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(spacing: 8) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { key in
                                keyButton(key)
                            }
                        }
                    }
                }
                VStack(spacing: 6) {
                    ForEach(ops) { key in
                        opButton(key.label, key.value)
                    }
                }
                .frame(width: 64)
            }
            .frame(height: 220)

            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Text("Cancelar")
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color(.systemGray4), in: RoundedRectangle(cornerRadius: 12))
                }
                Button(action: onDone) {
                    Text("Listo")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .buttonStyle(.plain)
        .padding(12)
        .background {
            Color(.secondarySystemBackground).ignoresSafeArea(edges: .bottom)
        }
    }

    private func keyButton(_ key: String) -> some View {
        Button { tap(key) } label: {
            Group {
                if key == "⌫" {
                    Image(systemName: "delete.left")
                } else {
                    Text(key)
                }
            }
            .font(.title2.weight(.medium))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func opButton(_ label: String, _ value: String) -> some View {
        Button { op(value) } label: {
            Text(label)
                .font(.title2.weight(.semibold))
                .foregroundStyle(value == "=" ? Color.white : accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(value == "=" ? accent : accent.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫":
            if !text.isEmpty { text.removeLast() }
        case ".":
            let current = text.split(whereSeparator: { "+-*/".contains($0) }).last.map(String.init) ?? ""
            if !current.contains(".") {
                let endsWithOp = text.last.map { "+-*/".contains($0) } ?? true
                text += (current.isEmpty || endsWithOp) ? "0." : "."
            }
        default:
            text += key
        }
    }

    private func op(_ v: String) {
        if v == "=" {
            if let r = ExprEval.evaluate(text) { text = plainAmount(round2(r)) }
            return
        }
        guard !text.isEmpty else { return }
        if let last = text.last, "+-*/".contains(last) { text.removeLast() }
        text += v
    }
}
