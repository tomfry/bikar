import Foundation

// `tr` without Apple's Foundation.
//
// On Apple's platforms `tr("\(name) passed you")` takes a `String.LocalizationValue`, and Foundation finds the line
// for its key (`%@ passed you`) in the app's Localizable.strings and slots the values in. Foundation elsewhere (Linux,
// Android, Windows) has no `String.LocalizationValue` and no string tables, so there BikarCore brings both:
//
//   - `PortableLocalizationValue` stands in for `String.LocalizationValue` (and is given that name where Foundation has
//     none), so every `tr("…")` in the packages compiles as it is. It makes the same key from a literal that Apple's
//     does, and keeps the values.
//   - `StringsTable` is one language's Localizable.strings, read from the same files the Apple app ships
//     (Bikar/Resources/Languages/<code>.lproj). The app there tells `Localizer.shared` where they are (`stringsFolder`),
//     or hands it a table (`setStrings`).
//   - `tr` there looks the key up in the rider's language's table and slots the values in; without the files, or
//     without a line for the key, it's the English.
//
// All of it is built on every platform, so the Mac's tests run it (PortableLocalizationTests, which also checks its
// English against Apple's); only `tr` itself differs (Language.swift). Not here yet: the plural forms in
// Localizable.stringsdict (a key with one takes its line from Localizable.strings, as a count of "other").

/// Text for `tr`, with the values slotted into it kept apart: what `String.LocalizationValue` is on Apple's platforms.
public struct PortableLocalizationValue: ExpressibleByStringInterpolation, Equatable, Sendable {
    /// A value slotted into the text.
    public enum Argument: Equatable, Sendable {
        case text(String)
        case integer(Int64)
        case unsigned(UInt64)
        case real(Double)

        /// How it's written in a key: `%@`, `%lld`, `%llu` or `%lf`, as Apple's keys have it.
        var specifier: String {
            switch self {
            case .text: "%@"
            case .integer: "%lld"
            case .unsigned: "%llu"
            case .real: "%lf"
            }
        }

        /// As it reads in `locale`: a whole number grouped as the language groups it (1,234 · 1.234 · 1 234), as Apple's
        /// `tr` writes one.
        func written(in locale: Locale) -> String {
            switch self {
            case .text(let s): s
            case .integer(let n): n.formatted(.number.locale(locale))
            case .unsigned(let n): n.formatted(.number.locale(locale))
            case .real(let x): x.formatted(.number.locale(locale).precision(.fractionLength(6)))
            }
        }
    }

    /// The line's key in Localizable.strings: the English, with `%@` for a String and `%lld` for an Int.
    public var key: String
    public var arguments: [Argument]

    /// A key as it is, with nothing to slot in (`trData`'s texts from data).
    public init(_ key: String) {
        self.key = key
        arguments = []
    }

    /// A literal without values is its own key, percent signs and all ("10 min at 90%, 4 min easy").
    public init(stringLiteral value: String) { self.init(value) }

    public init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [Argument] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity + interpolationCount * 4)
            arguments.reserveCapacity(interpolationCount)
        }

        /// Beside a value, a literal percent sign is doubled in the key ("\(n)% up" is `%lld%% up`).
        public mutating func appendLiteral(_ literal: String) { key += literal.replacingOccurrences(of: "%", with: "%%") }

        mutating func append(_ argument: Argument) {
            key += argument.specifier
            arguments.append(argument)
        }

        public mutating func appendInterpolation(_ value: String) { append(.text(value)) }
        public mutating func appendInterpolation(_ value: Substring) { append(.text(String(value))) }
        public mutating func appendInterpolation(_ value: Character) { append(.text(String(value))) }
        public mutating func appendInterpolation(_ value: Int) { append(.integer(Int64(value))) }
        public mutating func appendInterpolation(_ value: Int64) { append(.integer(value)) }
        public mutating func appendInterpolation(_ value: Int32) { append(.integer(Int64(value))) }
        public mutating func appendInterpolation(_ value: Int16) { append(.integer(Int64(value))) }
        public mutating func appendInterpolation(_ value: Int8) { append(.integer(Int64(value))) }
        public mutating func appendInterpolation(_ value: UInt) { append(.unsigned(UInt64(value))) }
        public mutating func appendInterpolation(_ value: UInt64) { append(.unsigned(value)) }
        public mutating func appendInterpolation(_ value: UInt32) { append(.unsigned(UInt64(value))) }
        public mutating func appendInterpolation(_ value: UInt16) { append(.unsigned(UInt64(value))) }
        public mutating func appendInterpolation(_ value: UInt8) { append(.unsigned(UInt64(value))) }
        public mutating func appendInterpolation(_ value: Double) { append(.real(value)) }
        public mutating func appendInterpolation(_ value: Float) { append(.real(Double(value))) }
    }

    /// The text in a language: `table`'s line for the key (the key itself, the English, without one) with the values
    /// slotted in, written as `locale` writes them.
    public func resolved(in table: StringsTable?, locale: Locale) -> String {
        let template = table?.entries[key] ?? key
        // Nothing to slot in: the line as it is, as Apple's is ("10 min at 90%" keeps its percent sign).
        guard !arguments.isEmpty else { return template }
        return Self.format(template, arguments.map { $0.written(in: locale) })
    }

    /// `template` with each specifier replaced by the value it names: in turn (`%@`, `%lld`), or by number where a
    /// translation moved them (`%2$@`). `%%` is a percent sign. A specifier with no value for it is left out.
    static func format(_ template: String, _ values: [String]) -> String {
        let s = Array(template.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0, next = 0
        while i < s.count {
            guard s[i] == "%" else { out.append(s[i]); i += 1; continue }
            guard i + 1 < s.count else { out.append("%"); break }
            if s[i + 1] == "%" { out.append("%"); i += 2; continue }
            // %[n$][flags, width, precision][length]conversion
            var j = i + 1, digits = 0, position: Int?
            while j < s.count, let d = Int(String(s[j])), s[j].isASCII { digits = digits * 10 + d; j += 1 }
            if j < s.count, s[j] == "$", j > i + 1 { position = digits; j += 1 } else { j = i + 1 }
            while j < s.count, "0123456789.+-# hlLqzjt".unicodeScalars.contains(s[j]) { j += 1 }
            guard j < s.count, "@dDiuUfFeEgGsScCxXo".unicodeScalars.contains(s[j]) else {
                // Not a specifier after all (a translator's stray percent sign): as written.
                out.append("%"); i += 1; continue
            }
            let index = position.map { $0 - 1 } ?? next
            if position == nil { next += 1 }
            if values.indices.contains(index) { out.append(contentsOf: values[index].unicodeScalars) }
            i = j + 1
        }
        return String(out)
    }
}

/// One language's Localizable.strings: each key (the English) and its line.
public struct StringsTable: Equatable, Sendable {
    public var entries: [String: String]

    public init(entries: [String: String] = [:]) { self.entries = entries }

    /// Reads a .strings file's text: `"key" = "value";` lines, with `/* */` and `//` comments and the escapes
    /// `\"`, `\\`, `\n`, `\t`, `\r` and `\Uxxxx`. Reads what it can: a line it can't make out is skipped.
    public init(strings text: String) {
        let s = Array(text.unicodeScalars)
        var i = 0
        var entries: [String: String] = [:]
        func skipSpace() {
            while i < s.count {
                if s[i].properties.isWhitespace || s[i] == "\u{FEFF}" { i += 1; continue }
                if s[i] == "/", i + 1 < s.count, s[i + 1] == "*" {
                    i += 2
                    while i + 1 < s.count, !(s[i] == "*" && s[i + 1] == "/") { i += 1 }
                    i = Swift.min(i + 2, s.count)
                    continue
                }
                if s[i] == "/", i + 1 < s.count, s[i + 1] == "/" {
                    while i < s.count, s[i] != "\n" { i += 1 }
                    continue
                }
                break
            }
        }
        func quoted() -> String? {
            guard i < s.count, s[i] == "\"" else { return nil }
            i += 1
            var out = String.UnicodeScalarView()
            while i < s.count {
                let c = s[i]
                i += 1
                if c == "\"" { return String(out) }
                guard c == "\\", i < s.count else { out.append(c); continue }
                let e = s[i]
                i += 1
                switch e {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                case "u", "U":
                    let hex = String(String.UnicodeScalarView(s[i..<Swift.min(i + 4, s.count)]))
                    if hex.count == 4, let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) { out.append(u); i += 4 }
                default: out.append(e)
                }
            }
            return nil
        }
        func toNextLine() { while i < s.count, s[i] != "\n" { i += 1 } }
        while true {
            skipSpace()
            guard i < s.count else { break }
            guard let key = quoted() else { toNextLine(); continue }
            skipSpace()
            guard i < s.count, s[i] == "=" else { toNextLine(); continue }
            i += 1
            skipSpace()
            guard let value = quoted() else { toNextLine(); continue }
            skipSpace()
            if i < s.count, s[i] == ";" { i += 1 }
            entries[key] = value
        }
        self.entries = entries
    }

    /// Reads a Localizable.strings file (UTF-8, or UTF-16 with a byte-order mark).
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let text = String(data: data, encoding: utf16 ? .utf16 : .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        self.init(strings: text)
    }
}

extension Localizer {
    /// `text` in the rider's language from the tables Bikar reads itself (`stringsFolder`, `setStrings`): what `tr`
    /// is where Foundation has no string tables.
    public func portable(_ text: PortableLocalizationValue) -> String {
        let lang = language
        return text.resolved(in: strings(for: lang.code), locale: lang.locale)
    }
}

#if !canImport(Darwin)
extension String {
    /// Foundation here has none: BikarCore's own stands in, so `String.LocalizationValue` means the same everywhere.
    public typealias LocalizationValue = PortableLocalizationValue
}
#endif
