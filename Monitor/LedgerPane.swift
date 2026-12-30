import SwiftUI
import BikarCore

/// The ledger this server keeps (docs/ledger.md): its records, the other archive servers it copies, how it's taking
/// records in, its disk, the daily tally, and the latest totals per course, map by map.
struct LedgerPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Toggle("Keep the ledger", isOn: $model.ledgerEnabled)
                        .disabled(!model.relayEnabled)
                        .help(model.relayEnabled ? "Keep everyone's rides, results, best laps and ratings for good, and copy other servers'"
                              : "The ledger runs on the relay: turn the relay on first")
                    Text("Riders' rides, race results, best laps and map ratings, kept for good and copied between servers. Nothing waits for it: riders' phones keep their own until a server takes them.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach([model.relayProblem, model.identityNotice].compactMap { $0 }, id: \.self) { Text($0).foregroundStyle(.orange) }
                LedgerBoard(ledger: model.ledger, on: model.ledgerEnabled && model.relayEnabled)
            }
            .padding(20)
        }
    }
}

/// The ledger without controls (also what `-pane ledger -snapshot` draws).
struct LedgerBoard: View {
    let ledger: LedgerWatch
    let on: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !on {
                Text("The ledger is off. This server relays riders but keeps none of their records.").foregroundStyle(.secondary)
            } else if !ledger.running {
                Text("The ledger starts with the relay.").foregroundStyle(.secondary)
            } else {
                facts
                TallyCard(ledger: ledger)
                LedgerTotals(ledger: ledger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var facts: some View {
        let a = ledger.archive
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            card("Records kept", "\(a.stored)", [
                LedgerBoard.topics(a.byTopic),
                "from \(a.writers) rider\(a.writers == 1 ? "" : "s") and servers",
            ])
            card("Other archive servers", "\(a.archivePeers)", [
                a.archivePeers == 0 ? "none linked: records are kept here alone for now" : "linked, copying each other's records",
                a.syncRounds > 0 ? "compared \(a.syncRounds) time\(a.syncRounds == 1 ? "" : "s")" : "not compared yet",
            ])
            card("Catching up", a.syncing ? "Yes" : "Up to date", [
                a.syncing ? "from \(a.syncSources) server\(a.syncSources == 1 ? "" : "s"): \(a.syncInFlight) asked, \(a.syncQueued) waiting" : "nothing to fetch from other servers",
                "\(a.syncPulled) record\(a.syncPulled == 1 ? "" : "s") fetched from them in all",
            ])
            card("Taking in", "\(a.received)", [
                "records taken from riders and servers · \(a.refused) refused",
                "\(a.waitingOffers) offer\(a.waitingOffers == 1 ? "" : "s") waiting their turn · \(a.wanted) asked for",
            ])
            card("Busy", "\(a.busySent)", [
                "times this server said it was busy (riders wait and come back)",
                "\(a.busyReceived) heard from other servers · \(a.served) packets served",
            ])
            card("On disk", Format.bytes(a.diskBytes), [
                a.diskError ? "the ledger can't be written: it carries on in memory" : "\(Format.bytes(a.bytes)) of live records",
                "in Application Support › Ledger › \(ledger.network)",
            ], warn: a.diskError)
        }
    }

    private func card(_ title: String, _ value: String, _ lines: [String], warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 24, weight: .heavy, design: .monospaced)).foregroundStyle(warn ? .orange : .white)
                .lineLimit(1).minimumScaleFactor(0.6)
            ForEach(lines, id: \.self) { Text($0).font(.caption).foregroundStyle(warn ? .orange : .secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }

    /// "214 rides · 12 results · 30 best laps · 4 ratings · 96 totals".
    static func topics(_ by: [UInt8: Int]) -> String {
        let names: [(GameTopic, String)] = [(.ridden, "ride"), (.result, "result"), (.lap, "best lap"), (.rating, "rating"), (.tally, "total")]
        let parts = names.compactMap { t, n in by[t.rawValue].map { LedgerTotals.count($0, n) } }
        return parts.isEmpty ? "none yet" : parts.joined(separator: " · ")
    }
}

/// The daily tally: whether this Mac signs totals, the last day it added up, and who checked it.
struct TallyCard: View {
    let ledger: LedgerWatch

    var body: some View {
        let t = ledger.tally
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("DAILY TALLY").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(t.trusted ? "This server is a tally server" : "This server keeps and copies records, and signs no totals")
                    .font(.callout).foregroundStyle(t.trusted ? .green : .secondary)
                Spacer()
                if t.working { ProgressView().controlSize(.small) }
            }
            if t.trusted {
                if t.settling {
                    Text("Just started: catching up from the other servers before it adds anything up.").foregroundStyle(.secondary)
                }
                if let d = t.lastDay {
                    Text("Last added up: \(LedgerDay.name(d))" + (t.lastRun.map { " at \(Date(timeIntervalSince1970: $0).formatted(date: .omitted, time: .shortened))" } ?? "")
                         + (t.lastRecords > 0 || t.lastTallies > 0 ? " · \(t.lastRecords) records counted, \(t.lastTallies) totals signed" : ""))
                    Text(checked(t)).foregroundStyle(t.disagreedBy.isEmpty ? (t.agreedBy.isEmpty ? Color.secondary : .green) : .orange)
                } else if !t.settling {
                    Text("Each day at 00:15 UTC it adds up the day before, signs the totals and chains the day to the last.").foregroundStyle(.secondary)
                }
                if t.attested > 0 { Text("Checked \(t.attested) of the other tally servers' days: agreed with \(t.agreed).").foregroundStyle(.secondary) }
                if let p = t.problem { Text(p).foregroundStyle(.orange) }
            } else if let key = ledger.key {
                Text("Its totals would count only if the maintainer added its key to the map gallery's tally keys:")
                    .foregroundStyle(.secondary)
                Text("bikar gallery tallies --add \(key.hex)").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [.purple.opacity(0.22), .cyan.opacity(0.10)], startPoint: .leading, endPoint: .trailing)))
    }

    private func checked(_ t: LedgerServer.Status) -> String {
        var s: [String] = []
        if !t.agreedBy.isEmpty { s.append("agreed by \(t.agreedBy.joined(separator: ", "))") }
        if !t.disagreedBy.isEmpty { s.append("disputed by \(t.disagreedBy.joined(separator: ", "))") }
        return s.isEmpty ? "No other tally server has checked it yet." : "Checked by other tally servers: " + s.joined(separator: "; ")
    }
}

/// The tally keys' latest totals, map by map, each map's courses under it.
struct LedgerTotals: View {
    let ledger: LedgerWatch

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Latest totals").font(.title2.bold())
                Text("everyone's rides, as the tally servers signed them").foregroundStyle(.secondary)
            }
            if let s = ledger.totals, let day = s.day {
                Text("Up to the end of \(day), signed by \(s.signer ?? "?") · " + (s.attested ? "checked by another tally server" : "not checked by another tally server yet")
                     + ". Riders are weighted as ratings are: a key first seen lately counts for less.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(s.maps, id: \.id) { m in map(m) }
            } else {
                Text("No totals yet. A tally server signs them each day at 00:15 UTC, and they reach this server with the rest of the ledger.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func map(_ m: RiddenSummary.Map) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "map").foregroundStyle(.secondary)
                Text(m.name).font(.title3.bold())
                Text("\(Self.riders(m.riders)) · \(Self.count(m.rides, "ride")) · \(Self.count(m.laps, "lap")) · \(Self.km(m.metres)) · \(Self.riders(m.riders30)) in the last 30 days")
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(m.courses, id: \.id) { c in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(c.name).font(.headline)
                            Spacer()
                            Text(Self.riders(c.riders)).monospacedDigit().bold()
                        }
                        Text("\(Self.count(c.rides, "ride")) · \(Self.count(c.laps, "lap")) · \(Self.km(c.metres))").font(.caption).foregroundStyle(.secondary)
                        Text("\(Self.riders(c.riders30)) in the last 30 days" + (c.versions > 1 ? " · \(c.versions) versions of the course" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
                }
            }
        }
        .padding(.top, 4)
    }

    /// "12 riders", "3.4 riders": weighted, so not always whole.
    static func riders(_ x: Double) -> String {
        let s = x.rounded() == x ? String(Int(x)) : String(format: "%.1f", x)
        return "\(s) rider\(x == 1 ? "" : "s")"
    }

    static func km(_ metres: Int) -> String { String(format: "%.0f km", Double(metres) / 1000) }

    /// "1 ride", "8 rides".
    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
}
