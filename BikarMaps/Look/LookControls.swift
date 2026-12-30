import SwiftUI
import UIKit
import BikarCore

// The rows Look's forms are made of. Every value in a map's files is optional: a row shows the value the map gives, or
// (dimmed, "from the country") what Bikar uses without one, and a reset button takes the map's own value away again.

/// A small button that clears a field back to Bikar's own.
struct LookReset: View {
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "arrow.uturn.backward.circle.fill").accessibilityLabel("Reset") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help(help)
    }
}

/// The caption under a row whose value is Bikar's own.
struct LookInheritedNote: View {
    var text = "From the country"
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.tertiary).lineLimit(1).fixedSize()
    }
}

/// A colour: a well for any colour (the colour panel), its code to read or type over, and a reset. The code is the map
/// file's `#rrggbb`; it takes what Bikar's Kit page takes (`ColourCode`: `#rrggbb`, `rrggbb`, `#rgb`, `rgb(r, g, b)`,
/// any case) and says why it won't take anything else.
struct LookColourRow: View {
    let title: String
    var help = ""
    let value: UInt32?
    /// What's drawn without one (shown dimmed), if known.
    var inherited: UInt32?
    var inheritedNote = "From the country"
    var required = false
    let set: (UInt32?) -> Void

    @State private var text = ""
    @State private var problem: ColourCode.Problem?
    @FocusState private var typing: Bool

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 8) {
                    ColorPicker(title, selection: Binding(get: { Self.cg(value ?? inherited ?? 0x808080) },
                                                          set: { set(Self.hex($0)) }), supportsOpacity: false)
                        .labelsHidden()
                        .opacity(value == nil ? 0.55 : 1)
                        .help("Any colour, from the colour panel")
                    TextField("#rrggbb", text: $text)
                        .font(.body.monospaced())
                        .frame(width: 132)
                        .focused($typing)
                        .onSubmit { enter() }
                        .foregroundStyle(value == nil && problem == nil ? .secondary : .primary)
                        .help("A colour code: #rrggbb, #rgb or rgb(r, g, b), each 0 to 255")
                    if value != nil, !required {
                        LookReset(help: "Use \(inheritedNote.lowercased()) instead") { set(nil) }
                    } else if value == nil {
                        LookInheritedNote(text: inheritedNote)
                    }
                }
                if let problem {
                    Text(problem.message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
        } label: {
            Text(title).help(help)
        }
        .onAppear { text = shown }
        .onChange(of: value) { if !typing { text = shown; problem = nil } }
        .onChange(of: inherited) { if value == nil, !typing { text = shown } }
        .onChange(of: typing) { if !typing { enter() } }
    }

    /// The code the field shows: the map's colour, or what's drawn without one.
    private var shown: String { (value ?? inherited).map(MapColour.hex) ?? "" }

    /// The code typed: the map's colour from now on (written as the file's `#rrggbb`), or why not, under the row.
    private func enter() {
        switch ColourCode.parse(text) {
        case .success(let c):
            problem = nil
            if c != value { set(c) }
            text = MapColour.hex(c)
        case .failure(.empty):
            problem = nil
            text = shown
        case .failure(let p):
            problem = p
        }
    }

    static func cg(_ c: UInt32) -> CGColor {
        let (r, g, b) = ColourCode.components(c)
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// The panel's colour in sRGB (a wide-gamut one brought to its nearest edge).
    static func hex(_ c: CGColor) -> UInt32 {
        let s = CGColorSpace(name: CGColorSpace.sRGB).flatMap { c.converted(to: $0, intent: .defaultIntent, options: nil) } ?? c
        let k = (s.components ?? []).map { Double($0) }
        if k.count >= 3 { return ColourCode.colour(red: k[0], green: k[1], blue: k[2]) }
        let white = k.first ?? 0
        return ColourCode.colour(red: white, green: white, blue: white)
    }
}

/// A number: a slider over its usual range, a field for any value in its full range, and a reset.
struct LookNumberRow: View {
    let title: String
    var help = ""
    let value: Double?
    var inherited: Double?
    var inheritedNote = "From the country"
    /// What the field accepts.
    let range: ClosedRange<Double>
    /// What the slider covers (the usual values), if not the whole range.
    var slider: ClosedRange<Double>?
    var places = 2
    var unit = ""
    var required = false
    let set: (Double?) -> Void

    @State private var text = ""

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                let s = slider ?? range
                Slider(value: Binding(get: { min(max(value ?? inherited ?? s.lowerBound, s.lowerBound), s.upperBound) },
                                      set: { set(lookRounded($0, places)) }), in: s)
                    .opacity(value == nil ? 0.55 : 1)
                    .frame(minWidth: 120)
                TextField("", text: $text)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(width: 64)
                    .foregroundStyle(value == nil ? .secondary : .primary)
                    .onSubmit(commitText)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary).frame(minWidth: 14, alignment: .leading) }
                if value != nil, !required {
                    LookReset(help: "Use \(inheritedNote.lowercased()) instead") { set(nil) }
                } else if value == nil {
                    LookInheritedNote(text: inheritedNote)
                }
            }
        } label: {
            Text(title).help(help.isEmpty ? "\(format(range.lowerBound))–\(format(range.upperBound))\(unit.isEmpty ? "" : " " + unit)" : help)
        }
        .onAppear(perform: refresh)
        .onChange(of: value) { refresh() }
        .onChange(of: inherited) { refresh() }
    }

    private func refresh() { text = (value ?? inherited).map(format) ?? "" }

    private func format(_ x: Double) -> String { JSONValue.canonicalNumber(lookRounded(x, places)) }

    private func commitText() {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty, !required { set(nil); return }
        guard let x = Double(t.replacingOccurrences(of: ",", with: ".")), x.isFinite else { refresh(); return }
        set(min(max(lookRounded(x, places), range.lowerBound), range.upperBound))
        refresh()
    }
}

/// One of a few choices, or nothing (Bikar's own).
struct LookChoiceRow<T: Hashable>: View {
    let title: String
    var help = ""
    let value: T?
    let choices: [(T, String)]
    var none = "From the country"
    var allowsNone = true
    let set: (T?) -> Void

    var body: some View {
        Picker(selection: Binding(get: { value }, set: { set($0) })) {
            if allowsNone { Text(none).tag(T?.none) }
            ForEach(choices, id: \.0) { c in Text(c.1).tag(Optional(c.0)) }
        } label: {
            Text(title).help(help)
        }
    }
}

/// A switch that may be left unset (the map says nothing: Bikar's own).
struct LookFlagRow: View {
    let title: String
    var help = ""
    let value: Bool?
    var inherited = false
    let set: (Bool?) -> Void
    var body: some View {
        LabeledContent {
            HStack {
                Toggle(title, isOn: Binding(get: { value ?? inherited }, set: { set($0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .opacity(value == nil ? 0.6 : 1)
                if value != nil { LookReset(help: "Use Bikar's own instead") { set(nil) } }
                else { LookInheritedNote() }
            }
        } label: { Text(title).help(help) }
    }
}

/// A texture from the map's textures/ (or none), with its picture.
struct LookTextureRow: View {
    let title: String
    var help = ""
    let value: String?
    let textures: [String]
    let project: MapProject
    var pixelArt = false
    var noneTitle = "None"
    let set: (String?) -> Void
    /// Opens Textures to add one.
    var onAdd: (() -> Void)?

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                LookTextureThumb(data: value.flatMap { project.data("textures/" + $0) }, pixelArt: pixelArt)
                    .frame(width: 28, height: 28)
                Picker(title, selection: Binding(get: { value }, set: { set($0) })) {
                    Text(noneTitle).tag(String?.none)
                    if let value, !textures.contains(value) { Text("\(value) (missing)").tag(Optional(value)) }
                    ForEach(textures, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .labelsHidden()
                if let onAdd {
                    Button("Add…", action: onAdd).help("Add a picture to the map's textures")
                }
            }
        } label: { Text(title).help(help) }
    }
}

/// A texture's picture, small, decoded off the main thread and kept.
struct LookTextureThumb: View {
    let data: Data?
    var pixelArt = false
    @State private var image: UIImage?
    @State private var loaded: Data?

    var body: some View {
        ZStack {
            LookCheckerboard()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(pixelArt ? .none : .medium)
                    .aspectRatio(contentMode: .fit)
            } else if data == nil {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
        .task(id: data) {
            guard data != loaded else { return }
            loaded = data
            guard let data else { image = nil; return }
            image = await Task.detached(priority: .userInitiated) { LookPictures.thumbnail(data, side: 256) }.value
        }
    }
}

/// The grey checks drawn behind a picture's clear parts.
struct LookCheckerboard: View {
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = 6
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.82)))
            var y: CGFloat = 0, row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : s
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(Color(white: 0.68)))
                    x += 2 * s
                }
                y += s
                row += 1
            }
        }
    }
}

/// A banner across the top of an editor: the map can't be changed (Bikar's own, or an opened file), or a file doesn't
/// read.
struct LookBanner: View {
    let project: MapProject
    var parseError: String?
    var file = ""
    @Environment(Studio.self) private var studio
    var body: some View {
        if project.isReadOnly {
            HStack {
                Label("This map is read-only (Bikar's own, or a file you opened). Edit a copy to change it.", systemImage: "lock")
                    .font(.callout)
                Spacer()
                Button("Edit a Copy") { studio.editCopy() }
                    .help("Copy the map into My Maps and open the copy")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
        } else if let parseError {
            Label("\(file) doesn't read as JSON (\(parseError)). Fix it in a text editor; Look won't write over it.", systemImage: "exclamationmark.triangle")
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// The map's issues in one file (or files starting with a prefix), as a short list.
struct LookIssueList: View {
    let project: MapProject
    /// Paths as `MapIssue.path` starts them (`theme.json`, `skins/ash.json`, `cast.json riders[2]`).
    let prefixes: [String]
    var body: some View {
        let issues = (project.report?.issues ?? []).filter { i in prefixes.contains { i.path == $0 || i.path.hasPrefix($0 + " ") || i.path.hasPrefix($0 + ".") || i.path.hasPrefix($0 + "[") } }
        if !issues.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(issues.enumerated()), id: \.offset) { _, i in
                    Label {
                        Text(i.path.isEmpty ? i.message : "\(i.path): \(i.message)").font(.callout).textSelection(.enabled)
                    } icon: {
                        Image(systemName: i.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(i.isError ? .red : .orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background((issues.contains(where: \.isError) ? Color.red : Color.orange).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// The name filter's verdict on a piece of text: a tick, or what's wrong.
struct LookVerdict: View {
    let problem: String?
    var okText = "OK"
    var body: some View {
        if let problem {
            Label(problem, systemImage: "xmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        } else {
            Label(okText, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        }
    }
}
