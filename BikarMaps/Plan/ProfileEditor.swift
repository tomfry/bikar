import SwiftUI
import BikarCore

/// The strip under Plan's map: the active route's profile (or one of its forks'), as a chart you can drag each leg's
/// gradient on and a table of its legs, with the three fixes the check asks for.
struct ProfileEditor: View {
    let state: PlanState
    /// The legs while a gradient is being dragged on the chart (written when the drag ends).
    @State private var draft: [PlanLeg]?
    @State private var dragLeg: Int?
    @State private var dragStart: Double = 0

    private var legs: [PlanLeg] { draft ?? state.legs }
    private var edit: Bool { state.editable }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            Divider()
            if state.activeRoute == nil {
                ContentUnavailableView("No Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text("Add a route to give it a profile."))
            } else {
                HStack(spacing: 0) {
                    chart
                        .padding(.leading, 8)
                        .padding(.vertical, 8)
                        .frame(minWidth: 260)
                    Divider()
                    table
                        .frame(width: 470)
                }
            }
        }
        .background(Color(uiColor: .secondarySystemBackground))
    }

    // MARK: The bar

    private var toolbar: some View {
        let target = state.legsTarget
        let sum = LegsMath.total(legs)
        let off = target > 0 ? sum / target - 1 : 0
        let rise = LegsMath.rise(legs)
        let fork = state.profileFork
        // A fork's other road climbs what the main road does between the junctions; a lap comes back to its start.
        let main = fork.flatMap { state.mainRise(fork: $0) }
        let riseOff = rise - (main ?? 0)
        let steep = LegsMath.steepest(legs, lap: target, closed: fork == nil)
        let lengthOK = fork == nil ? abs(off) <= LegsMath.lengthTolerance : (0.8...1.25).contains(1 + off)
        return HStack(spacing: 10) {
            if let route = state.activeRoute, !route.forks.isEmpty {
                Picker("Profile", selection: Binding(get: { state.profileFork ?? -1 }, set: { state.profileFork = $0 < 0 ? nil : $0; state.selectedLeg = nil })) {
                    Text("Main road").tag(-1)
                    ForEach(Array(route.forks.enumerated()), id: \.offset) { f, fork in Text(fork.name ?? "Fork \(f + 1)").tag(f) }
                }
                .labelsHidden()
                .fixedSize()
            } else {
                Text("Profile").font(.headline)
            }
            chip(ok: lengthOK, symbol: "arrow.left.and.right",
                 text: "\(PlanInspector.km(sum)) of \(PlanInspector.km(target))" + (abs(off) >= 0.001 ? String(format: " (%+.1f%%)", off * 100) : ""),
                 help: fork == nil ? "The legs add up to this; the road is drawn this long. They must agree within 5%."
                                   : "The other road's legs add up to this; it's drawn this long.")
            if let main {
                chip(ok: abs(riseOff) <= 10, symbol: "arrow.up.arrow.down",
                     text: String(format: "Rises %+.0f m · main road %+.0f m", rise, main),
                     help: "The two roads meet again at the same height: the other road climbs what the main road does between the junctions (within 10 m).")
            } else {
                chip(ok: abs(rise) <= 10, symbol: "arrow.up.arrow.down",
                     text: "↑\(Int(clamped: LegsMath.ascent(legs).rounded())) ↓\(Int(clamped: LegsMath.descent(legs).rounded())) m",
                     help: "A loop climbs as much as it descends (within 10 m; the flats are tilted to take up the rest).")
            }
            chip(ok: steep < LegsMath.limit, symbol: "angle", text: String(format: "Max %.1f%%", steep),
                 help: "Every gradient stays under 20% as the road is ridden: the most a map's road may have.")
            Spacer(minLength: 0)
            Button("Fit Legs to the Drawn Length") { state.setLegs(LegsMath.fit(legs, to: target), action: "Fit Legs") }
                .disabled(!edit || abs(off) < 0.0005 || target <= 0)
                .help("Stretches every leg by the same share so they add up to the road as drawn.")
            if let main {
                Button("Match the Main Road") { state.setLegs(LegsMath.match(legs, rise: main), action: "Match the Main Road") }
                    .disabled(!edit || abs(riseOff) < 0.5)
                    .help("Shares the difference out over the other road's legs, so it climbs what the main road does between the junctions.")
            } else {
                Button("Balance Climbing") { state.setLegs(LegsMath.balance(legs), action: "Balance Climbing") }
                    .disabled(!edit || abs(rise) < 0.5)
                    .help("Eases the bigger of the climbing and the descending to match the other, so the lap ends where it starts.")
            }
            Button("Keep Under 20%") { state.setLegs(LegsMath.keepUnder(legs, rise: main), action: "Keep Under 20%") }
                .disabled(!edit || steep < LegsMath.safe)
                .help("Eases any leg steeper than 19.5% and gives the height it loses to the legs beside it.")
        }
        .controlSize(.small)
    }

    private func chip(ok: Bool, symbol: String, text: String, help: String) -> some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption.monospacedDigit())
            .foregroundStyle(ok ? Color.secondary : Color.orange)
            .labelStyle(.titleAndIcon)
            .help(help)
            .lineLimit(1)
    }

    // MARK: The chart

    private var chart: some View {
        let target = max(state.legsTarget, 1)
        let start = state.profileFork == nil ? (state.activeRoute?.startHeight ?? 0) : 0
        let closed = state.profileFork == nil
        let prof = LegsMath.profile(legs, lap: target, startHeight: start, closed: closed)
        let (_, grades) = LegsMath.ridden(legs, lap: target, closed: closed)
        let hs = prof.map(\.h)
        let lo = (hs.min() ?? 0), hi = (hs.max() ?? 1)
        let span = max(hi - lo, 20)
        let base = lo - span * 0.15, top = lo + span * 1.15
        return GeometryReader { geo in
            let w = geo.size.width - 44, h = geo.size.height - 18
            let x = { (s: Double) -> CGFloat in 40 + CGFloat(s / target) * w }
            let y = { (z: Double) -> CGFloat in CGFloat(1 - (z - base) / (top - base)) * h }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    // Height lines, every so many metres.
                    for z in Self.marks(from: base, to: top, step: Self.niceStep(top - base)) {
                        var line = Path()
                        line.move(to: CGPoint(x: 40, y: y(z)))
                        line.addLine(to: CGPoint(x: 40 + w, y: y(z)))
                        ctx.stroke(line, with: .color(.secondary.opacity(0.18)), lineWidth: 1)
                        ctx.draw(Text("\(Int(clamped: z)) m").font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: 20, y: y(z)))
                    }
                    // Each leg, filled in its gradient's colour.
                    for i in 0..<max(prof.count - 1, 0) {
                        let a = prof[i], b = prof[i + 1]
                        var area = Path()
                        area.move(to: CGPoint(x: x(a.s), y: h))
                        area.addLine(to: CGPoint(x: x(a.s), y: y(a.h)))
                        area.addLine(to: CGPoint(x: x(b.s), y: y(b.h)))
                        area.addLine(to: CGPoint(x: x(b.s), y: h))
                        area.closeSubpath()
                        let g = grades[ifAny: i] ?? 0
                        let selected = state.selectedLeg == i
                        ctx.fill(area, with: .color(Self.gradeColour(g).opacity(selected ? 0.95 : 0.7)))
                        if legs[ifAny: i]?.isSprint == true {
                            ctx.fill(Path(CGRect(x: x(a.s), y: h - 4, width: x(b.s) - x(a.s), height: 4)), with: .color(.green))
                        }
                        if selected {
                            ctx.stroke(area, with: .color(.yellow), lineWidth: 2)
                        }
                    }
                    // The line on top, and a mark at each leg's start.
                    var line = Path()
                    for (k, p) in prof.enumerated() {
                        let pt = CGPoint(x: x(p.s), y: y(p.h))
                        if k == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
                    }
                    ctx.stroke(line, with: .color(.primary.opacity(0.8)), lineWidth: 1.5)
                    // Names of the climbs and sprints.
                    for (i, l) in legs.enumerated() {
                        guard let n = l.name, prof.indices.contains(i + 1) else { continue }
                        let mid = (prof[i].s + prof[i + 1].s) / 2
                        let topY = min(y(prof[i].h), y(prof[i + 1].h))
                        // Climbs over their top, sprints along the foot of the chart.
                        let at = l.isSprint ? CGPoint(x: x(mid), y: h - 11) : CGPoint(x: x(mid), y: max(topY - 9, 6))
                        ctx.draw(Text(n).font(.system(size: 9, weight: .semibold)).foregroundStyle(l.isSprint ? Color(hex: 0x157A3A) : .red), at: at)
                    }
                    // Kilometres along the bottom.
                    for s in Self.marks(from: 0, to: target + 1, step: max(Self.niceStep(target), 50)) {
                        let words = s == 0 ? "0" : s < 1000 ? "\(Int(clamped: s)) m" : String(format: "%g km", (s / 100).rounded() / 10)
                        ctx.draw(Text(words).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: x(s), y: h + 9))
                    }
                    // Where the pointer is on the map's route.
                    if let u = state.profileHover {
                        var mark = Path()
                        mark.move(to: CGPoint(x: x(u * target), y: 0))
                        mark.addLine(to: CGPoint(x: x(u * target), y: h))
                        ctx.stroke(mark, with: .color(.yellow), lineWidth: 1.5)
                    }
                }
                if let i = dragLeg, let g = grades[ifAny: i], prof.indices.contains(i + 1) {
                    Text(String(format: "%.1f%%", g))
                        .font(.caption.bold().monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.thickMaterial, in: Capsule())
                        .position(x: x((prof[i].s + prof[i + 1].s) / 2), y: max(min(y(prof[i + 1].h), y(prof[i].h)) - 16, 10))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let s = Double((p.x - 40) / max(w, 1)) * target
                    state.profileHover = s >= 0 && s <= target ? s / target : nil
                case .ended:
                    state.profileHover = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let s = Double((v.startLocation.x - 40) / max(w, 1)) * target
                        guard let i = Self.leg(at: s, prof: prof) else { return }
                        if dragLeg == nil {
                            dragLeg = i
                            dragStart = legs[i].grade
                            state.selectedLeg = i
                        }
                        guard edit, abs(v.translation.height) > 2, let k = dragLeg else { return }
                        var l = draft ?? state.legs
                        // Up the chart is steeper: a point is a tenth of a percent, ⇧ for finer.
                        let g = (dragStart - Double(v.translation.height) * 0.08)
                        l[k].grade = min(max((g * 10).rounded() / 10, -15), 15)
                        draft = l
                    }
                    .onEnded { _ in
                        if let d = draft, let i = dragLeg {
                            state.setLegs(d, action: "Change Gradient")
                            state.selectedLeg = i
                        }
                        draft = nil
                        dragLeg = nil
                    }
            )
            .help("Drag a leg up or down to change its gradient. Click one to select it in the table and on the map.")
        }
    }

    static func leg(at s: Double, prof: [(s: Double, h: Double)]) -> Int? {
        guard prof.count >= 2 else { return nil }
        for i in 0..<(prof.count - 1) where s >= prof[i].s && s <= prof[i + 1].s { return i }
        return s < 0 ? 0 : prof.count - 2
    }

    /// The multiples of `step` from `from` to `to` (a chart's lines): none for numbers too big to step between.
    static func marks(from: Double, to: Double, step: Double) -> [Double] {
        guard from.isFinite, to.isFinite, step.isFinite, step > 0, to >= from, (to - from) / step < 200, from + step > from, to + step > to else { return [] }
        let first = (from / step).rounded(.up) * step
        return (0...Int((to - from) / step)).map { first + Double($0) * step }.filter { $0 <= to }
    }

    static func niceStep(_ span: Double) -> Double {
        let raw = max(span / 4, 0.001)
        let p = pow(10, floor(log10(raw)))
        for m in [1.0, 2, 5, 10] where raw <= m * p { return m * p }
        return 10 * p
    }

    static func gradeColour(_ g: Double) -> Color {
        let a = abs(g)
        if g < -1 { return Color(hex: 0x5B8DD6) }
        switch a {
        case ..<1.5: return Color(hex: 0x8FBF6A)
        case ..<4: return Color(hex: 0xD9C24A)
        case ..<7: return Color(hex: 0xE89A3A)
        case ..<10: return Color(hex: 0xE0602E)
        default: return Color(hex: 0xB02A2A)
        }
    }

    // MARK: The table

    private var table: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("#").frame(width: 24, alignment: .trailing)
                Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                Text("Length").frame(width: 78, alignment: .trailing)
                Text("Grade").frame(width: 62, alignment: .trailing)
                Text("").frame(width: 76)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(legs.enumerated()), id: \.offset) { i, leg in
                            LegRow(index: i, leg: leg, selected: state.selectedLeg == i, editable: edit,
                                   select: { state.selectedLeg = i },
                                   change: { l in var all = state.legs; all[i] = l; state.setLegs(all, action: "Change Leg") },
                                   split: { state.setLegs(LegsMath.split(state.legs, at: i), action: "Split Leg") },
                                   join: i + 1 < legs.count ? { state.setLegs(LegsMath.join(state.legs, at: i), action: "Join Legs") } : nil,
                                   delete: legs.count > 1 ? {
                                       var all = state.legs
                                       all.remove(at: i)
                                       state.setLegs(all, action: "Delete Leg")
                                       state.selectedLeg = nil
                                   } : nil)
                            .id(i)
                            Divider().opacity(0.5)
                        }
                        if edit {
                            Button("Add a Leg", systemImage: "plus") {
                                var all = state.legs
                                all.append(PlanLeg(length: 200, grade: 0))
                                state.setLegs(all, action: "Add Leg")
                                state.selectedLeg = all.count - 1
                            }
                            .buttonStyle(.borderless)
                            .padding(8)
                        }
                    }
                }
                .onChange(of: state.selectedLeg) { _, i in if let i { withAnimation { proxy.scrollTo(i, anchor: .center) } } }
            }
        }
    }
}

/// One leg in the table: its name, length and gradient to type, a sprint flag, and split, join and delete.
private struct LegRow: View {
    let index: Int
    let leg: PlanLeg
    let selected: Bool
    let editable: Bool
    let select: () -> Void
    let change: (PlanLeg) -> Void
    let split: () -> Void
    let join: (() -> Void)?
    let delete: (() -> Void)?

    @State private var name = ""
    @State private var length = ""
    @State private var grade = ""
    @FocusState private var focus: Field?
    enum Field { case name, length, grade }

    var body: some View {
        HStack(spacing: 6) {
            Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
            Button {
                var l = leg
                l.kind = leg.isSprint ? "road" : "sprint"
                if l.isSprint, (l.name ?? "").isEmpty { l.name = "Sprint" }
                change(l)
            } label: {
                Image(systemName: leg.isSprint ? "flag.checkered" : (leg.name != nil ? "mountain.2.fill" : "road.lanes"))
                    .foregroundStyle(leg.isSprint ? .green : leg.name != nil ? .red : .secondary)
                    .frame(width: 18)
            }
            .buttonStyle(.borderless)
            .disabled(!editable)
            .help(leg.isSprint ? "A sprint: click to make it an ordinary leg" : "Click to make it a sprint. Name a leg to make it a climb.")
            TextField("", text: $name, prompt: Text(leg.isSprint ? "Sprint's name" : "Name a climb"))
                .textFieldStyle(.plain)
                .focused($focus, equals: .name)
                .onSubmit { commit(.name) }
                .disabled(!editable)
            TextField("", text: $length)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 58)
                .focused($focus, equals: .length)
                .onSubmit { commit(.length) }
                .disabled(!editable)
            Text("m").font(.caption).foregroundStyle(.secondary)
            TextField("", text: $grade)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 46)
                .foregroundStyle(abs(leg.grade) >= LegsMath.limit ? .red : .primary)
                .focused($focus, equals: .grade)
                .onSubmit { commit(.grade) }
                .disabled(!editable)
            Text("%").font(.caption).foregroundStyle(.secondary)
            Menu {
                Button("Split in Two", systemImage: "scissors", action: split)
                if let join { Button("Join With the Next", systemImage: "arrow.down.right.and.arrow.up.left", action: join) }
                if let delete { Button("Delete", systemImage: "trash", role: .destructive, action: delete) }
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel("Leg actions")
            }
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .frame(width: 30)
            .disabled(!editable)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { select() }
        .onAppear(perform: load)
        .onChange(of: leg) { _, _ in if focus == nil { load() } }
        .onChange(of: focus) { old, _ in if let old { commit(old) } }
    }

    private func load() {
        name = leg.name ?? ""
        length = PlanNumberField.format(leg.length, 0)
        grade = PlanNumberField.format(leg.grade, 2)
    }

    private func commit(_ f: Field) {
        var l = leg
        switch f {
        case .name:
            let n = name.trimmingCharacters(in: .whitespaces)
            l.name = n.isEmpty ? nil : n
        case .length:
            guard let v = Double(length.replacingOccurrences(of: ",", with: "")), v >= 1 else { load(); return }
            l.length = min(v.rounded(), 100_000)
        case .grade:
            guard let v = Double(grade.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) else { load(); return }
            l.grade = min(max((v * 100).rounded() / 100, -50), 50)
        }
        if l != leg { change(l) } else { load() }
    }
}
