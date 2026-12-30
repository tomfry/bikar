import SwiftUI
import BikarCore

/// A number to edit in Plan's inspector: typed, then taken when you press Return or move on. Out-of-range numbers are
/// brought into range; what isn't a number puts the old value back.
struct PlanNumberField: View {
    let title: String
    let value: Double
    var unit: String = ""
    var digits: Int = 1
    var range: ClosedRange<Double>? = nil
    var help: String? = nil
    var disabled = false
    let commit: (Double) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(title, text: $text)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 92)
                    .focused($focused)
                    .onSubmit(apply)
                    .disabled(disabled)
                if !unit.isEmpty {
                    Text(unit).foregroundStyle(.secondary).frame(minWidth: 18, alignment: .leading)
                }
            }
        } label: {
            Text(title)
        }
        .help(help ?? "")
        .onAppear { text = Self.format(value, digits) }
        .onChange(of: value) { _, v in if !focused { text = Self.format(v, digits) } }
        .onChange(of: focused) { _, f in if !f { apply() } }
    }

    private func apply() {
        let cleaned = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: unit, with: "").trimmingCharacters(in: .whitespaces)
        guard var v = Double(cleaned), v.isFinite else { text = Self.format(value, digits); return }
        if let range { v = min(max(v, range.lowerBound), range.upperBound) }
        let k = pow(10, Double(digits))
        v = (v * k).rounded() / k
        text = Self.format(v, digits)
        if v != value { commit(v) }
    }

    static func format(_ v: Double, _ digits: Int) -> String {
        let f = NumberFormatter()
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        f.usesGroupingSeparator = abs(v) >= 10_000
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
}

/// A line of text to edit in the inspector, taken when you press Return or move on.
struct PlanTextField: View {
    let title: String
    let value: String
    var prompt: String = ""
    var axis: Axis = .horizontal
    var disabled = false
    let commit: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent {
            TextField(title, text: $text, prompt: Text(prompt), axis: axis)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .lineLimit(axis == .vertical ? 2...5 : 1...1)
                .focused($focused)
                .onSubmit(apply)
                .disabled(disabled)
        } label: {
            Text(title)
        }
        .onAppear { text = value }
        .onChange(of: value) { _, v in if !focused { text = v } }
        .onChange(of: focused) { _, f in if !f { apply() } }
    }

    private func apply() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t != value { commit(t) }
    }
}

/// The check's findings about one thing, under its fields.
struct PlanIssues: View {
    let issues: [MapIssue]
    var body: some View {
        if !issues.isEmpty {
            Section("From the Check") {
                ForEach(Array(issues.prefix(8).enumerated()), id: \.offset) { _, i in
                    Label {
                        Text(i.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: i.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(i.isError ? .red : .orange)
                    }
                }
                if issues.count > 8 { Text("and \(issues.count - 8) more in Check").foregroundStyle(.secondary) }
            }
        }
    }
}

extension MapProject {
    /// The check's issues about one part of map.json (`routes[2]`), or of another file's list (`props[4]`).
    func planIssues(_ prefix: String) -> [MapIssue] {
        (report?.issues ?? []).filter { i in
            let p = i.path
            guard let r = p.range(of: prefix) else { return false }
            let after = p[r.upperBound...]
            return after.isEmpty || after.hasPrefix(".") || after.hasPrefix(" ") || after.hasPrefix("[")
        }
    }
}
