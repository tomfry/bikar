import SwiftUI
import BikarCore
import BikarApp

/// The ERG | GEARS switch: two halves of a capsule, the one you're in lit up. G on a keyboard flips it.
struct ResistanceModeSwitch: View {
    let mode: ResistanceMode
    var compact = false
    let set: (ResistanceMode) -> Void

    var body: some View {
        HStack(spacing: 2) {
            half(.erg, tr("ERG", comment: "Trainer mode where the trainer holds the power target. Usually kept as ERG. Very short."))
            half(.gears, tr("GEARS", comment: "Trainer mode where you change gear yourself. Very short."))
        }
        .padding(2)
        .background(Capsule().fill(Theme.glass))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25)))
        .background(
            // G flips between them, from a keyboard (an iPad's, a Mac's, or a Bluetooth one).
            Button(String()) { set(mode == .erg ? .gears : .erg) }.keyboardShortcut("g", modifiers: []).opacity(0)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("resistanceMode")
    }

    private func half(_ m: ResistanceMode, _ title: String) -> some View {
        let on = mode == m
        return Button { withAnimation(.snappy) { set(m) } } label: {
            Text(title).font(Theme.mono(11, .black)).lineLimit(1)
                .padding(.horizontal, compact ? 7 : 9).padding(.vertical, 7)
                .foregroundStyle(on ? Color.black : Color.white.opacity(0.7))
                .background(Capsule().fill(on ? (m == .gears ? Theme.lime : Theme.yellow) : Color.clear))
                .tapRoom(8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m == .erg ? "ERG mode: holds the watts" : "Gears mode: you choose the gear")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(m == .erg ? "modeERG" : "modeGears")
    }
}

/// The gear you're in, in GEARS. Not in ERG, where the gear isn't known (a Wattbike doesn't report it), so not guessed.
struct GearReadout: View {
    let gear: Int
    let active: Bool
    var size: CGFloat = 26

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("GEAR").font(Theme.mono(size * 0.34, .heavy)).foregroundStyle(Theme.glassLabel)
            Text(Format.integer(gear)).font(Theme.mono(size, .black)).monospacedDigit().contentTransition(.numericText())
                .foregroundStyle(active ? Theme.lime : Color.white.opacity(0.55))
            Text("/" + Format.integer(VirtualGears.count)).font(Theme.mono(size * 0.38, .bold)).foregroundStyle(Theme.glassLabel)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .animation(.snappy, value: gear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gear \(gear) of \(VirtualGears.count)")
        .accessibilityIdentifier("gearReadout")
    }
}

/// A big round shift button: up a gear (harder) or down (easier), with the arrow keys from a keyboard.
struct GearButton: View {
    let up: Bool
    var size: CGFloat = 76
    var enabled = true
    let action: () -> Void

    var body: some View {
        let color = up ? Theme.lime : Theme.cyan
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: up ? "chevron.up" : "chevron.down").font(.system(size: size * 0.32, weight: .black))
                Text(up ? "GEAR UP" : "GEAR DOWN").font(Theme.mono(size * 0.11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(RadialGradient(colors: [color.opacity(0.85), color.opacity(0.25)], center: .top, startRadius: 0, endRadius: size * 0.9)))
            .overlay(Circle().strokeBorder(color, lineWidth: 2))
            .shadow(color: color.opacity(0.6), radius: 12)
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .keyboardShortcut(up ? .upArrow : .downArrow, modifiers: [])
        .accessibilityLabel(up ? "Gear up" : "Gear down")
        .accessibilityIdentifier(up ? "gearUp" : "gearDown")
    }
}

/// ERG or GEARS and the gear, in one pill for tight spaces: tap to flip between them.
struct ResistancePill: View {
    let mode: ResistanceMode
    let gear: Int
    let flip: () -> Void

    var body: some View {
        let gears = mode == .gears
        Button(action: flip) {
            HStack(spacing: 4) {
                Text(gears ? "GEARS" : "ERG").font(Theme.mono(12, .black))
                // The gear only in GEARS: in ERG it isn't known (a Wattbike doesn't report it), so it isn't guessed.
                if gears {
                    Text(verbatim: "·").font(Theme.mono(10, .black)).opacity(0.6)
                    Text(Format.integer(gear)).font(Theme.mono(14, .black)).monospacedDigit().contentTransition(.numericText())
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(.black)
            .background(Capsule().fill(gears ? Theme.lime : Theme.yellow))
            .tapRoom(7)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("g", modifiers: [])
        .animation(.snappy, value: gear)
        .accessibilityLabel(gears ? "Gears mode, gear \(gear) of \(VirtualGears.count). Switch to ERG" : "ERG mode. Switch to gears")
        .accessibilityIdentifier("resistancePill")
    }
}

extension View {
    /// Taps count this far above and below what's drawn, for a sweaty hand, without changing the layout.
    func tapRoom(_ extra: CGFloat) -> some View {
        padding(.vertical, extra).contentShape(Rectangle()).padding(.vertical, -extra)
    }
}
