import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// Your kit: jersey, trim, shorts, helmet, socks, shoes, bike and skin tone, with your rider turning in 3D.
/// It's what you wear on every ride, and what other riders see when you ride together.
///
/// A page of its own that fills the window (iPhone, iPad and Mac alike): the rider large, beside the choices in a window
/// wider than it's tall (`Room.sideBySide`), above them otherwise, and Done at the top as on Bikar's other full-screen
/// pages. Every colour is Bikar's swatches, any colour at all from the system's picker (the colour panel on a Mac), or
/// a code typed in (`ColourCode`: `#FF8000`, `rgb(255, 128, 0)`). A kit keeps any colour exactly: it's saved,
/// worn in the 3D ride and sent in your card as `0xRRGGBB`.
///
/// The jerseys are the kit's catalogue (`JerseyCatalogue`: data, drawn by `JerseyArt`), in the order they unlock: by
/// level, then by feat. A locked one says what unlocks it. The jerseys won on the road (the world champion's neon,
/// the leaders') are shown apart: they go over your kit while you hold them.
struct KitView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// A colour being chosen in the system's picker, shown at once in its row and kept (saved, synced, put on your card
    /// and on the rider) once it's settled for a moment: a drag through the picker changes it many times a second.
    @State private var draft: Kit?
    @State private var keeping: Task<Void, Never>?
    /// The kit tried on with `-bikar-kit-try` (screenshots), in place of keeping it.
    @State private var tried: Kit?
    /// The page's room leaving the keyboard out, for its layout: a code being typed mustn't turn the page side by side
    /// (an iPad's keyboard leaves a portrait window wider than it's tall, and the field would go with the old layout).
    @State private var room: CGSize = .zero

    /// Your kit as it's kept.
    private var saved: Kit { tried ?? app.progress.progress.kit }

    var body: some View {
        let kept = JerseyTesting.kit(saved)
        let shown = draft.map(JerseyTesting.kit) ?? kept
        GeometryReader { geo in
            if Room.sideBySide(room == .zero ? geo.size : room) {
                HStack(spacing: 0) {
                    stage(kept)
                        .frame(width: geo.size.width * 0.5)
                        .overlay(alignment: .trailing) { Rectangle().fill(Theme.neon.opacity(0.35)).frame(width: 1) }
                    choices(kept, shown, padding: 24)
                }
            } else {
                VStack(spacing: 0) {
                    stage(kept)
                        .frame(height: geo.size.height * (geo.size.width >= 600 ? 0.46 : 0.44))
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.neon.opacity(0.35)).frame(height: 1) }
                    choices(kept, shown, padding: 16)
                }
            }
        }
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { room = g.size }
                    .onChange(of: g.size) { _, size in room = size }
            }
            .ignoresSafeArea(.keyboard)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Kit")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: tr("Kit"), subtitle: JerseyCatalogue.shared.design(kept.pattern).map { trData($0.name) }) {
                keepNow()
                dismiss()
            }
        }
        .onDisappear { keepNow() }
    }

    private var facts: JerseyFacts { JerseyTesting.facts(app.progress.progress.jerseyFacts) }

    /// The rider in your kit, turning, with Surprise me under them.
    private func stage(_ kit: Kit) -> some View {
        // Your own design, in its true colours, with the cuffs you've earned (the neon jersey goes over it on the road).
        KitPreview(kit: kit, cuffs: WorldsBook.myWorn().cuffs)
            .overlay(alignment: .bottomTrailing) {
                Button { surprise(draft ?? saved) } label: {
                    Label("Surprise me", systemImage: "dice.fill")
                        .font(Theme.mono(12, .heavy))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(Capsule().fill(Theme.panel.opacity(0.88)))
                        .overlay(Capsule().strokeBorder(Theme.violet.opacity(0.75), lineWidth: 1))
                        .shadow(color: Theme.violet.opacity(0.45), radius: 8)
                        .contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                .padding(14)
                .accessibilityIdentifier("kit-surprise")
            }
    }

    private func choices(_ kit: Kit, _ shown: Kit, padding: CGFloat) -> some View {
        ScrollView {
            options(kit, shown)
                .padding(padding)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("kit-options")
    }

    private func options(_ kit: Kit, _ shown: Kit) -> some View {
        let wear = Kit.neutrals + Kit.colors.filter { !Kit.neutrals.contains($0) }
        let catalogue = JerseyCatalogue.shared
        let open = catalogue.unlocked(facts).count
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Jersey", comment: "Kit page: the heading over the jersey designs."),
                              trailing: "\(Format.integer(open))/\(Format.integer(catalogue.choosable.count))")
                designs(kit)
            }
            VStack(alignment: .leading, spacing: 8) {
                colour(tr("Jersey colour", comment: "Kit page: the heading over the jersey's main colours."), "jersey", Kit.colors, \.colorHex, shown)
                Text("Any colour you like: tap the colour wheel, or type a code such as #FF8000 or rgb(255, 128, 0).",
                     comment: "Kit page: under the jersey's colours, how to choose a colour that isn't a swatch. The colour wheel is the round rainbow button after the swatches. Keep #FF8000 and rgb(255, 128, 0) exactly as they are.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            colour(tr("Trim", comment: "Kit page: the heading over the jersey's second colour (its trim)."), "trim", Kit.colors, \.accentHex, shown)
            colour(tr("Shorts", comment: "Kit page: the heading over the shorts' colours."), "shorts", wear, \.shortsHex, shown)
            colour(tr("Helmet", comment: "Kit page: the heading over the helmet's colours."), "helmet", Kit.colors, \.helmetHex, shown)
            colour(tr("Socks", comment: "Kit page: the heading over the socks' colours."), "socks", Kit.colors, \.socksHex, shown)
            colour(tr("Shoes", comment: "Kit page: the heading over the shoes' colours."), "shoes", wear, \.shoesHex, shown)
            colour(tr("Bike", comment: "Kit page: the heading over the bike's colours."), "bike", wear, \.bikeHex, shown)
            colour(tr("Skin tone", comment: "Kit page: the heading over the rider's skin tones."), "skin", Kit.skins, \.skinHex, shown)
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Won on the road", comment: "Kit page: the heading over jerseys you can only win in races (the champion's, the leaders')."))
                wonOnTheRoad(kit)
            }
            Text("New jerseys unlock every few levels up to level 50, and for feats: 100 rides, Everest's height climbed, your first win and a weekly series. Every name and logo on them is made up for Bikar.")
                .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
        }
    }

    /// One part's colour: the swatches, any colour, and its code.
    private func colour(_ title: String, _ id: String, _ palette: [UInt32], _ part: WritableKeyPath<Kit, UInt32>, _ kit: Kit) -> some View {
        KitColourChoice(title: title, id: id, palette: palette, selected: kit[keyPath: part],
                        choose: { c in change { $0[keyPath: part] = c } },
                        picking: { c in pick { $0[keyPath: part] = c } })
    }

    /// A change kept at once: a design, a swatch, a code.
    private func change(_ edit: (inout Kit) -> Void) {
        keeping?.cancel()
        keeping = nil
        var k = draft ?? saved
        draft = nil
        edit(&k)
        keep(k)
    }

    /// A change from the system's picker: shown at once, kept when it's settled.
    private func pick(_ edit: (inout Kit) -> Void) {
        var k = draft ?? saved
        edit(&k)
        guard k != draft ?? saved else { return }
        draft = k
        keeping?.cancel()
        keeping = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            keepNow()
        }
    }

    /// Keeps the colour being picked now (the page is closing, or the picker has settled).
    private func keepNow() {
        keeping?.cancel()
        keeping = nil
        guard let k = draft else { return }
        draft = nil
        if k != saved { keep(k) }
    }

    /// Your kit from now on: saved, synced to your other devices, on your card for riders you meet (or only tried on).
    private func keep(_ k: Kit) {
        if JerseyTesting.tryOn { tried = k } else { app.setKit(k) }
    }

    /// The designs you choose from, in the order they unlock. Locked ones say what unlocks them.
    private func designs(_ kit: Kit) -> some View {
        let catalogue = JerseyCatalogue.shared
        let have = facts
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 12) {
            ForEach(catalogue.choosable) { d in
                let unlocked = catalogue.isUnlocked(d, have)
                let chosen = kit.pattern == d.id
                Button { change { $0.pattern = d.id } } label: {
                    tile(d, kit, chosen: chosen, locked: !unlocked, caption: unlocked ? trData(d.name) : d.unlock.label)
                }
                .buttonStyle(.plain)
                .disabled(!unlocked)
                .accessibilityIdentifier("jersey-\(d.id.rawValue)")
                .accessibilityLabel(unlocked ? tr("\(trData(d.name)) jersey", comment: "Kit page, VoiceOver: a jersey design. %@ is its name.")
                                    : tr("\(trData(d.name)) jersey, locked: \(d.unlock.blurb.inSentence)", comment: "Kit page, VoiceOver: a locked jersey design. Placeholder 1 is its name, 2 what unlocks it."))
                .accessibilityValue(unlocked ? "unlocked" : "locked")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    /// The world champion's neon jersey, the KOM's and the sprint leader's: worn over your own kit while you hold them, never chosen.
    private func wonOnTheRoad(_ kit: Kit) -> some View {
        let catalogue = JerseyCatalogue.shared
        let worn = WorldsBook.myWorn()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(catalogue.worn) { d in
                    let holds = d.unlock == .worn(.worlds) && worn.neon != nil
                    tile(d, kit, chosen: holds, locked: false, caption: d.unlock.label)
                        .frame(maxWidth: 96)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("worn-\(d.id.rawValue)")
                        .accessibilityLabel(tr("\(trData(d.name)) jersey: \(d.unlock.blurb.inSentence)", comment: "Kit page, VoiceOver: a jersey won in races. Placeholder 1 is its name, 2 how it's won."))
                }
            }
            Text(worldsLine(worn)).font(Theme.body(12, .medium)).foregroundStyle(worn.cuffs ? Theme.yellow : Theme.dim)
                .accessibilityIdentifier("worlds-status")
        }
    }

    private func worldsLine(_ worn: WornTitles) -> String {
        let next = Format.date(Worlds.next(after: Date()), .dateTime.weekday(.wide).day().month(.wide).hour().minute())
        if let t = worn.neon {
            return tr("You're the Cat \(t.category.rawValue) world champion: the neon jersey is yours until the next Worlds, \(next). Neon cuffs are yours for life.",
                      comment: "Kit page: placeholder 1 is your race category's letter (A to D), 2 the date and time of the next World Championships.")
        }
        if worn.cuffs {
            return tr("Neon cuffs on every jersey: you've been world champion, and they're yours for life. Next Worlds: \(next).",
                      comment: "Kit page: %@ is the date and time of the next World Championships.")
        }
        return tr("Win your category's World Championships (the last Saturday of every month, 18:00 UTC; next: \(next)) to wear the neon jersey until the next, and neon cuffs for life. The KOM and sprint jerseys go to the leaders in a race.",
                  comment: "Kit page: %@ is the date and time of the next World Championships. KOM is the best climber's jersey.")
    }

    private func tile(_ d: JerseyDesign, _ kit: Kit, chosen: Bool, locked: Bool, caption: String) -> some View {
        VStack(spacing: 4) {
            // The design's picture as it wraps round the jersey: the back in the middle, the collar at the top.
            Image(uiImage: RetroTextures.jersey(d.id, color: UIColor(hex: kit.colorHex), accent: UIColor(hex: kit.accentHex)))
                .resizable().aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(chosen ? Theme.yellow : Color.white.opacity(0.15), lineWidth: chosen ? 3 : 1))
                .overlay {
                    if locked {
                        ZStack { Color.black.opacity(0.58); Image(systemName: "lock.fill").foregroundStyle(.white) }
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            Text(caption.inCapitals)
                .font(Theme.mono(8, .heavy)).foregroundStyle(locked ? Theme.dim : .white).lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    /// A random kit from what you've unlocked: a jersey colour with a contrasting trim, and the rest to match.
    private func surprise(_ kit: Kit) {
        var k = kit
        k.pattern = JerseyCatalogue.shared.unlocked(facts).randomElement()?.id ?? .solid
        k.colorHex = Kit.colors.randomElement()!
        k.accentHex = Kit.colors.filter { $0 != k.colorHex }.randomElement()!
        k.helmetHex = [k.colorHex, k.accentHex, 0xFFFFFF, 0x16161C].randomElement()!
        k.shortsHex = Kit.neutrals.randomElement()!
        k.socksHex = [k.colorHex, k.accentHex, 0xF4F4F6].randomElement()!
        k.shoesHex = [0xF2F2F2, 0x16161C, k.colorHex].randomElement()!
        k.bikeHex = (Kit.neutrals + [k.colorHex, k.accentHex]).randomElement()!
        change { $0 = k }
    }
}

/// One part of the kit's colour: Bikar's swatches, then any colour from the system's picker (the round rainbow well; on a
/// Mac it opens the colour panel), and the colour's code in the heading, to read or to type over (`ColourCode`).
/// A colour that isn't a swatch shows as one of its own, chosen, before the well.
private struct KitColourChoice: View {
    let title: String
    /// For tests: `code-jersey`, `any-jersey`.
    let id: String
    let palette: [UInt32]
    let selected: UInt32
    /// A swatch or a code: kept at once.
    let choose: (UInt32) -> Void
    /// The system's picker: shown at once, kept when it settles.
    let picking: (UInt32) -> Void

    @State private var code = ""
    @State private var problem: ColourCode.Problem?
    @FocusState private var typing: Bool

    /// What the empty field shows (a code, the same in every language).
    private static let prompt = "#RRGGBB"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A section's heading (as `SectionHeader`), its code at the end of the line: the title keeps its width first.
            HStack(spacing: 10) {
                Text(title.uppercased(with: Localizer.shared.locale))
                    .font(Theme.mono(12, .bold))
                    .labelTracking(3)
                    .foregroundStyle(Theme.neon)
                    .layoutPriority(1)
                Rectangle().fill(Theme.neon.opacity(0.35)).frame(height: 1)
                codeField
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36, maximum: 48), spacing: 8)], spacing: 8) {
                ForEach(palette, id: \.self) { hex in swatch(hex) }
                if !palette.contains(selected) { swatch(selected) }
                // Only a colour that differs is a change: the well handing back the colour it was given (as the Mac's does
                // when it's redrawn, a step off after its own colour space) would otherwise keep putting off keeping it.
                ColorPicker(selection: Binding(get: { Self.cg(selected) }, set: { c in
                    let picked = Self.code(c)
                    if !Self.same(picked, selected) { picking(picked) }
                }), supportsOpacity: false) {
                    Text(tr("\(title): any colour", comment: "Kit page, VoiceOver: the round rainbow button that opens the system's colour picker for one part of the kit. %@ is the part (Jersey colour, Helmet)."))
                }
                .labelsHidden()
                .frame(width: 36, height: 36)
                .accessibilityIdentifier("any-\(id)")
            }
            if let problem {
                Text(problem.message)
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.magenta)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("code-problem-\(id)")
            }
        }
        .onAppear { code = ColourCode.hex(selected) }
        .onChange(of: selected) {
            guard !typing else { return }
            code = ColourCode.hex(selected)
            problem = nil
        }
        .onChange(of: typing) { if !typing { enter() } }
    }

    private var codeField: some View {
        TextField(Self.prompt, text: $code)
            .font(Theme.mono(12, .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.asciiCapable)
            .submitLabel(.done)
            .focused($typing)
            .onSubmit { enter() }
            .padding(.horizontal, 10)
            .frame(width: 140 * Theme.textScale, height: 30 * Theme.textScale)
            .background(Capsule().fill(Theme.faint))
            .overlay(Capsule().strokeBorder(problem == nil ? Color.white.opacity(typing ? 0.5 : 0.18) : Theme.magenta, lineWidth: 1))
            // The whole capsule is the field, its ends included, and 44 pt tall to a finger.
            .contentShape(Rectangle().inset(by: -7))
            .simultaneousGesture(TapGesture().onEnded { typing = true })
            .accessibilityLabel(tr("\(title): colour code", comment: "Kit page, VoiceOver: the field showing one part of the kit's colour as a code (#FF8000), where a code can be typed. %@ is the part (Jersey colour, Helmet)."))
            .accessibilityIdentifier("code-\(id)")
    }

    private func swatch(_ hex: UInt32) -> some View {
        let on = selected == hex
        return Button { choose(hex) } label: {
            Circle().fill(Color(hex: hex)).frame(height: 36)
                .overlay(Circle().strokeBorder(on ? Color.white : Color.white.opacity(0.15), lineWidth: on ? 3 : 1))
                .overlay(Circle().strokeBorder(Color.black.opacity(on ? 0.6 : 0), lineWidth: 1).padding(3))
                // A 44 pt target: out to the middle of the gap round it.
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Colour \(String(format: "%06X", hex))", comment: "Kit page, VoiceOver: a colour swatch. %@ is its hex code (FF2E88)."))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The code typed: its colour kept, or why not said under the swatches (the typing stays, to put right).
    private func enter() {
        switch ColourCode.parse(code) {
        case .success(let c):
            problem = nil
            code = ColourCode.hex(c)
            if c != selected { choose(c) }
        case .failure(.empty):
            problem = nil
            code = ColourCode.hex(selected)
        case .failure(let p):
            // Said once (Return, then the field letting go, both enter it).
            if problem != p { UIAccessibility.post(notification: .announcement, argument: p.message) }
            problem = p
        }
    }

    static func cg(_ c: UInt32) -> CGColor {
        let (r, g, b) = ColourCode.components(c)
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// Two colours no more than a step apart in each of red, green and blue.
    static func same(_ a: UInt32, _ b: UInt32) -> Bool {
        let x = ColourCode.bytes(a), y = ColourCode.bytes(b)
        return abs(x.r - y.r) <= 1 && abs(x.g - y.g) <= 1 && abs(x.b - y.b) <= 1
    }

    /// The picker's colour in sRGB (a wide-gamut one brought to its nearest edge).
    static func code(_ c: CGColor) -> UInt32 {
        let s = CGColorSpace(name: CGColorSpace.sRGB).flatMap { c.converted(to: $0, intent: .defaultIntent, options: nil) } ?? c
        let k = (s.components ?? []).map { Double($0) }
        if k.count >= 3 { return ColourCode.colour(red: k[0], green: k[1], blue: k[2]) }
        let white = k.first ?? 0
        return ColourCode.colour(red: white, green: white, blue: white)
    }
}
