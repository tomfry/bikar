import SwiftUI
import BikarCore
import BikarApp

/// Builds a workout from blocks: a warm-up, steady riding, intervals in sets, sprints, ramps, a free ride and a
/// cool-down, each set with a few steppers, its target as a share of FTP, in watts or as a heart-rate zone. The shape
/// and the numbers update as you go; saving puts it in My workouts, and the share button sends it as a Bikar workout
/// file or a .zwo for other apps.
struct WorkoutBuilderView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State var draft: WorkoutDraft

    var body: some View {
        let ftp = app.profile.ftp
        let built = draft.build(id: id, ftp: ftp)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Name", text: $draft.name)
                    .font(Theme.mono(18, .heavy))
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
                    .accessibilityIdentifier("builderName")
                WorkoutStrip(workout: built, showsLabels: true)
                    .frame(height: 110)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x0A0618)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.violet.opacity(0.4)))
                    .animation(.snappy, value: built)
                    .accessibilityIdentifier("builderGraph")
                HStack(spacing: 0) {
                    stat(Format.clock(built.duration), tr("TIME"))
                    stat(Format.integer(Int(built.tss.rounded())), tr("TSS"))
                    stat(Format.integer(built.workCount), built.workCount == 1 ? tr("EFFORT") : tr("EFFORTS"))
                    stat(built.focus.title.inCapitals, tr("FOCUS"))
                }
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))

                SectionHeader(title: tr("Blocks", comment: "Workout builder: the heading over the workout's parts (warm-up, intervals…)."), trailing: Format.integer(draft.blocks.count))
                ForEach($draft.blocks) { $block in
                    BlockEditor(block: $block, ftp: ftp, maxHR: app.profile.maxHR,
                                canMoveUp: draft.blocks.first?.id != block.id, canMoveDown: draft.blocks.last?.id != block.id,
                                move: { by in move(block.id, by: by) }, remove: { withAnimation(.snappy) { draft.blocks.removeAll { $0.id == block.id } } })
                }
                Menu {
                    ForEach(WorkoutDraft.Block.Kind.allCases) { kind in
                        Button { add(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                    }
                } label: {
                    Label("ADD A BLOCK", systemImage: "plus").font(Theme.mono(13, .heavy))
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .foregroundStyle(Theme.cyan)
                        .background(Capsule().fill(Theme.faint))
                        .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
                }
                .accessibilityIdentifier("builderAdd")
                if draft.duration > 6 * 3600 {
                    Text("That's over six hours. Shorten it to save.").font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange)
                }
                if draft.blocks.contains(where: { $0.target == .watts }) {
                    Text("Watts are saved as a share of your threshold (\(Format.integer(Int(ftp))) W), so the workout follows your FTP when it changes.",
                         comment: "Workout builder: a note under the blocks when one is set in watts. %@ is the rider's FTP in watts.")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                if draft.blocks.contains(where: { $0.target == .heart }) {
                    Text("Heart-rate zones need a heart-rate strap. The power starts at the zone's usual level and moves to keep you in it; without a strap it stays there.",
                         comment: "Workout builder: a note under the blocks when one is set as a heart-rate zone.")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle("Build a workout")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: tr("Build a workout"), back: true, accessory: AnyView(WorkoutShareMenu(workout: built))) { dismiss() }
        }
        .safeAreaInset(edge: .bottom) {
            let ready = !draft.blocks.isEmpty && draft.duration >= 60 && draft.duration <= 6 * 3600
            MainButton(title: tr("Save").inCapitals, symbol: "checkmark", look: ready ? .go : .off) {
                app.workouts.save(built, draft: draft)
                // An edit to the workout that's chosen takes effect at once.
                if app.solo.workoutID == id { app.updateSolo { $0.choose(built) } }
                dismiss()
            }
            .accessibilityIdentifier("builderSave")
            .mainButtonBar()
        }
    }

    private func stat(_ v: String, _ l: String) -> some View { StatCell(v, l) }

    /// A new block goes before the cool-down, if there is one at the end.
    private func add(_ kind: WorkoutDraft.Block.Kind) {
        let block = WorkoutDraft.Block.new(kind)
        withAnimation(.snappy) {
            if kind != .cooldown, draft.blocks.last?.kind == .cooldown {
                draft.blocks.insert(block, at: draft.blocks.count - 1)
            } else {
                draft.blocks.append(block)
            }
        }
    }

    private func move(_ id: UUID, by: Int) {
        guard let i = draft.blocks.firstIndex(where: { $0.id == id }) else { return }
        let j = i + by
        guard draft.blocks.indices.contains(j) else { return }
        withAnimation(.snappy) { draft.blocks.swapAt(i, j) }
    }
}

/// One block's settings: a line saying what it is, how its target is set, and a stepper for each number that matters
/// to its kind.
private struct BlockEditor: View {
    @Binding var block: WorkoutDraft.Block
    let ftp: Double
    let maxHR: Double
    let canMoveUp: Bool
    let canMoveDown: Bool
    let move: (Int) -> Void
    let remove: () -> Void

    var body: some View {
        let color = Zone(pct: block.level(ftp: ftp)).color
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: block.kind.symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(block.kind.title.inCapitals).font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                    Text(block.summary(ftp: ftp)).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
                icon("chevron.up", tr("Move up", comment: "Workout builder, VoiceOver: moves a block earlier.")) { move(-1) }.disabled(!canMoveUp).opacity(canMoveUp ? 1 : 0.3)
                icon("chevron.down", tr("Move down", comment: "Workout builder, VoiceOver: moves a block later.")) { move(1) }.disabled(!canMoveDown).opacity(canMoveDown ? 1 : 0.3)
                icon("trash", tr("Delete block", comment: "Workout builder, VoiceOver: removes a block."), tint: Theme.magenta, action: remove)
            }
            if block.kind.targets.count > 1 { targetPicker }
            switch block.kind {
            case .warmup, .cooldown:
                length(3600)
                power(block.kind == .warmup ? tr("UP TO", comment: "Workout builder: the power a warm-up rises to. Very short, in capitals.")
                      : tr("FROM", comment: "Workout builder: the power a block starts at. Very short, in capitals."), $block.pct, 0.4...0.9)
            case .steady:
                length(4 * 3600)
                level(tr("POWER", comment: "Workout builder: a block's power. Very short, in capitals."), 0.4...1.2)
                cadence
            case .ramp:
                length(3600)
                if block.target == .watts {
                    watts(tr("FROM"), $block.fromWatts)
                    watts(tr("TO", comment: "Workout builder: the power a ramp ends at. Very short, in capitals."), $block.watts)
                } else {
                    power(tr("FROM"), $block.fromPct, 0.4...1.5)
                    power(tr("TO", comment: "Workout builder: the power a ramp ends at. Very short, in capitals."), $block.pct, 0.4...1.5)
                }
                cadence
            case .freeRide:
                length(4 * 3600)
                cadence
                Text("Ridden free: the trainer lets go of ERG and rides like the road, so you set the pace.",
                     comment: "Workout builder: under a free-ride block.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            case .intervals:
                row(tr("HOW MANY", comment: "Workout builder: how many intervals or sprints. Very short, in capitals."), Format.integer(block.reps)) { block.reps = (block.reps + $0).clamped(1, 30) }
                row(tr("EACH", comment: "Workout builder: how long each interval lasts. Very short, in capitals."), Format.clock(block.onSeconds)) { block.onSeconds = (block.onSeconds + Double($0) * (block.onSeconds + Double($0) > 120 ? 30 : 10)).clamped(10, 3600) }
                level(tr("POWER"), 0.6...2.0)
                row(tr("EASY BETWEEN", comment: "Workout builder: the easy riding between intervals. Short, in capitals."), Format.clock(block.offSeconds)) { block.offSeconds = (block.offSeconds + Double($0) * (block.offSeconds + Double($0) > 120 ? 30 : 10)).clamped(0, 1800) }
                power(tr("EASY AT", comment: "Workout builder: the power of the easy riding between intervals. Very short, in capitals."), $block.offPct, 0.3...0.75)
                row(tr("SETS", comment: "Workout builder: how many times the whole group of intervals is repeated. Very short, in capitals."), Format.integer(block.sets)) { block.sets = (block.sets + $0).clamped(1, 10) }
                    .accessibilityIdentifier("builderSets")
                if block.sets > 1 {
                    row(tr("BETWEEN SETS", comment: "Workout builder: the easy riding between sets of intervals. Short, in capitals."), Format.clock(block.setRestSeconds)) {
                        block.setRestSeconds = (block.setRestSeconds + Double($0) * 60).clamped(60, 1800)
                    }
                }
                cadence
            case .sprints:
                row(tr("HOW MANY", comment: "Workout builder: how many intervals or sprints. Very short, in capitals."), Format.integer(block.reps)) { block.reps = (block.reps + $0).clamped(1, 30) }
                row(tr("EACH"), tr("\(Format.integer(Int(block.onSeconds))) s", comment: "A time in seconds: %@ is the number. Very short.")) { block.onSeconds = (block.onSeconds + Double($0) * 5).clamped(5, 60) }
                level(tr("AIM FOR", comment: "Workout builder: the power to aim for in a sprint. Very short, in capitals."), 1.2...2.5)
                row(tr("EASY BETWEEN", comment: "Workout builder: the easy riding between intervals. Short, in capitals."), Format.clock(block.offSeconds)) { block.offSeconds = (block.offSeconds + Double($0) * 15).clamped(15, 600) }
                Text(block.onSeconds <= 30 ? "Ridden free: the trainer lets go of ERG for each sprint." : "Over 30 s, the trainer holds the target in ERG.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
        .neonCard(color.opacity(0.7), padding: 12)
    }

    /// % FTP, watts or a heart-rate zone, for the kinds that can take more than one.
    private var targetPicker: some View {
        HStack(spacing: 6) {
            ForEach(block.kind.targets) { t in
                Chip(title: t.title.inCapitals, selected: block.target == t, color: Theme.cyan) {
                    withAnimation(.snappy) { block.setTarget(t, ftp: ftp) }
                }
                .accessibilityIdentifier("builderTarget_\(t.rawValue)")
            }
        }
    }

    private func length(_ most: Double) -> some View {
        row(tr("LENGTH", comment: "Workout builder: how long a block lasts. Very short, in capitals."), Format.clock(block.seconds)) {
            block.seconds = (block.seconds + Double($0) * 60).clamped(60, most)
        }
    }

    /// The block's target, however it's set.
    @ViewBuilder private func level(_ label: String, _ range: ClosedRange<Double>) -> some View {
        switch block.target {
        case .ftp: power(label, $block.pct, range)
        case .watts: watts(label, $block.watts)
        case .heart: zone
        }
    }

    private var zone: some View {
        let z = HeartZone(rawValue: block.heartZone) ?? .z2
        let bpm = z.bpm(maxHR: maxHR)
        return VStack(alignment: .leading, spacing: 4) {
            row(tr("HEART ZONE", comment: "Workout builder: the heart-rate zone a block is ridden in. Short, in capitals."),
                tr("Zone \(z.rawValue) · \(z.title)", comment: "Workout builder: a heart-rate zone. %lld is its number (1 to 5), %@ its name (Endurance…).")) {
                block.heartZone = (block.heartZone + $0).clamped(1, 5)
            }
            Text("\(Format.integer(bpm.lowerBound))–\(Format.integer(bpm.upperBound)) bpm · starts at \(Format.integer(Int((z.typicalPower * ftp).rounded()))) W",
                 comment: "Workout builder: under a heart-rate zone. The zone's range in beats a minute, then the watts it starts at.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
        }
    }

    private var cadence: some View {
        row(tr("CADENCE", comment: "Workout builder: the pedalling speed to hold. Very short, in capitals."),
            block.cadence > 0 ? tr("\(Format.integer(block.cadence)) rpm", comment: "A cadence: %@ is pedal turns a minute.") : tr("Any", comment: "Workout builder: no cadence to hold. Very short.")) {
            block.cadence = block.cadence == 0 ? ($0 > 0 ? 90 : 0) : (block.cadence + $0 * 5 < 50 ? 0 : min(block.cadence + $0 * 5, 130))
        }
    }

    private func power(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        row(label, tr("\(Format.integer(Int((value.wrappedValue * 100).rounded())))% · \(Format.integer(Int((value.wrappedValue * ftp).rounded()))) W",
                      comment: "Workout builder: a power as a percentage of your threshold, then in watts.")) {
            value.wrappedValue = ((value.wrappedValue + Double($0) * 0.05) * 100).rounded() / 100
            value.wrappedValue = value.wrappedValue.clamped(range.lowerBound, range.upperBound)
        }
    }

    private func watts(_ label: String, _ value: Binding<Int>) -> some View {
        row(label, tr("\(Format.integer(value.wrappedValue)) W · \(Format.integer(Int((Double(value.wrappedValue) / max(ftp, 1) * 100).rounded())))%",
                      comment: "Workout builder: a power in watts, then as a percentage of your threshold.")) {
            value.wrappedValue = (value.wrappedValue + $0 * 5).clamped(50, 2000)
        }
    }

    /// A label, its value, and − and + to change it by one step.
    private func row(_ label: String, _ value: String, step: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(label).font(Theme.mono(10, .bold)).labelTracking(1.5).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6).frame(width: 104, alignment: .leading)
            Text(value).font(Theme.mono(14, .heavy)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            icon("minus", tr("Less \(label.inSentence)", comment: "Workout builder, VoiceOver: lowers a setting. %@ is the setting (length, power…).")) { step(-1) }
            icon("plus", tr("More \(label.inSentence)", comment: "Workout builder, VoiceOver: raises a setting. %@ is the setting (length, power…).")) { step(1) }
        }
    }

    private func icon(_ symbol: String, _ label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .black))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.faint))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2)))
        }
        .buttonStyle(PressScale())
        .foregroundStyle(tint)
        .accessibilityLabel(label)
    }
}

// MARK: - Sharing

/// Share a workout: as a Bikar workout file (with the coach's words, for another rider's Bikar) or as a Zwift `.zwo`
/// file, which most training apps read (`WorkoutZWO`). The files are written to a temporary folder as the menu appears.
struct WorkoutShareMenu: View {
    let workout: Workout
    @State private var files: WorkoutStore.ShareFiles?

    var body: some View {
        Menu {
            if let files {
                ShareLink(item: files.json) {
                    Label("Share as a Bikar workout", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("shareWorkoutJSON")
                ShareLink(item: files.zwo) {
                    Label("Export a .zwo file for other apps", systemImage: "arrow.up.doc")
                }
                .accessibilityIdentifier("shareWorkoutZWO")
            }
        } label: {
            Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.cyan)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Share or export the workout", comment: "Workouts, VoiceOver: the button that shares a workout as a file."))
        .accessibilityIdentifier("shareWorkout")
        .task(id: workout) { files = WorkoutStore.shareFiles(workout) }
    }
}
