import Foundation
import XCTest
@testable import BikarCore

/// Bikar's language files (Bikar/Resources/Languages, its README.md), checked as Tools/languages/check.py checks them:
/// every language has exactly English's keys, nothing is empty or malformed, and every placeholder (%@, %lld, %1$@)
/// matches the English. Translations still the same as the English are reported, not failed.
final class LanguageFilesTests: XCTestCase {
    static let folder: URL = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("Bikar/Resources/Languages")
    }()

    static let tables = ["Localizable.strings", "InfoPlist.strings"]

    // MARK: Reading a .strings file

    struct Entry { let key: String; let value: String; let line: Int }

    /// The entries of a .strings file, and what's wrong with its syntax.
    static func parse(_ text: String) -> (entries: [Entry], problems: [String]) {
        let s = Array(text.unicodeScalars)
        var i = 0, line = 1
        var entries: [Entry] = [], problems: [String] = []
        func skip() {
            while i < s.count, [" ", "\t", "\r", "\n", "\u{FEFF}"].contains(s[i]) {
                if s[i] == "\n" { line += 1 }
                i += 1
            }
        }
        func string() -> String? {
            i += 1
            var out = String.UnicodeScalarView()
            while i < s.count {
                let c = s[i]
                if c == "\"" { i += 1; return String(out) }
                if c == "\n" { line += 1 }
                if c == "\\" {
                    i += 1
                    guard i < s.count else { break }
                    switch s[i] {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "r": out.append("\r")
                    case "\"", "\\", "'": out.append(s[i])
                    case "u", "U":
                        let hex = String(String.UnicodeScalarView(s[(i + 1)..<min(i + 5, s.count)]))
                        if let v = UInt32(hex, radix: 16), hex.count == 4, let u = Unicode.Scalar(v) { out.append(u); i += 4 }
                        else { problems.append("line \(line): a \\u escape needs four hex digits") }
                    default: problems.append("line \(line): unknown escape \\\(s[i])")
                    }
                    i += 1
                    continue
                }
                out.append(c)
                i += 1
            }
            problems.append("line \(line): a string isn't closed")
            return nil
        }
        func toNextLine() { while i < s.count, s[i] != "\n" { i += 1 } }
        while true {
            skip()
            guard i < s.count else { break }
            if s[i] == "/", i + 1 < s.count, s[i + 1] == "*" {
                var j = i + 2
                while j + 1 < s.count, !(s[j] == "*" && s[j + 1] == "/") { if s[j] == "\n" { line += 1 }; j += 1 }
                if j + 1 >= s.count { problems.append("line \(line): a comment isn't closed"); break }
                i = j + 2
                continue
            }
            if s[i] == "/", i + 1 < s.count, s[i + 1] == "/" { toNextLine(); continue }
            guard s[i] == "\"" else { problems.append("line \(line): expected a \"key\""); toNextLine(); continue }
            let at = line
            guard let key = string() else { break }
            skip()
            guard i < s.count, s[i] == "=" else { problems.append("line \(line): expected = after \"\(key)\""); toNextLine(); continue }
            i += 1
            skip()
            guard i < s.count, s[i] == "\"" else { problems.append("line \(line): expected a value for \"\(key)\""); toNextLine(); continue }
            guard let value = string() else { break }
            skip()
            if i < s.count, s[i] == ";" { i += 1 } else { problems.append("line \(line): expected ; after \"\(key)\"") }
            entries.append(Entry(key: key, value: value, line: at))
        }
        return (entries, problems)
    }

    /// The format placeholders in a string, by position (unnumbered ones numbered in order): `%@` and `%1$@` are an
    /// object, `%lld`, `%d` an integer, `%f` a number. `%%` is a percent sign, not a placeholder.
    static func placeholders(_ s: String) -> [Int: String] {
        let re = try! NSRegularExpression(pattern: #"%(?:(\d+)\$)?[-+#0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|L|z|t|j)?([@dDiuUxXoOfFeEgGcCsSpaA])|%%"#)
        var out: [Int: String] = [:], next = 1
        let ns = s as NSString
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if ns.substring(with: m.range) == "%%" { continue }
            var pos = next
            if m.range(at: 1).location != NSNotFound { pos = Int(ns.substring(with: m.range(at: 1)))! } else { next += 1 }
            let conv = ns.substring(with: m.range(at: 2))
            out[pos] = conv == "@" ? "object" : "dDiuUxXoOc".contains(conv) ? "integer" : "fFeEgGaA".contains(conv) ? "number" : conv
        }
        return out
    }

    /// The whitespace a string starts and ends with: a translation keeps the English's, since it's joined to the text
    /// beside it (`"%@ · %@ kg · "` is followed by the W/kg).
    static func edges(_ s: String) -> [String] {
        let lead = String(s.prefix { $0.isWhitespace }), trail = String(s.reversed().prefix { $0.isWhitespace }.reversed())
        return s.allSatisfy(\.isWhitespace) ? [lead, ""] : [lead, trail]
    }

    static func load(_ url: URL) -> (entries: [String: Entry], problems: [String]) {
        guard let data = try? Data(contentsOf: url) else { return ([:], ["\(url.lastPathComponent): missing"]) }
        guard let text = String(data: data, encoding: .utf8) else { return ([:], ["\(url.path): isn't UTF-8"]) }
        let (entries, problems) = parse(text)
        var byKey: [String: Entry] = [:], out = problems.map { "\(url.path): \($0)" }
        for e in entries {
            if let first = byKey[e.key] { out.append("\(url.path):\(e.line): \"\(e.key)\" is here twice (also line \(first.line))") }
            byKey[e.key] = e
        }
        // What iOS reads: a file the system's own parser can't read would show nothing at all.
        if (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil, problems.isEmpty {
            out.append("\(url.path): iOS can't read it")
        }
        return (byKey, out)
    }

    // MARK: The checks

    /// Every problem in the language files, and the untranslated counts.
    static func check() -> (errors: [String], untranslated: [String: Int]) {
        var errors: [String] = [], untranslated: [String: Int] = [:]
        let en = folder.appendingPathComponent("en.lproj")
        var english: [String: [String: Entry]] = [:]
        for table in tables {
            let (d, p) = load(en.appendingPathComponent(table))
            errors += p
            english[table] = d
            for e in d.values where e.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.append("en \(table): \"\(e.key)\" is empty") }
        }
        let enPlural = (NSDictionary(contentsOf: en.appendingPathComponent("Localizable.stringsdict")) as? [String: Any]) ?? [:]
        let folders = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".lproj") }
        for f in folders.sorted() where f != "en.lproj" {
            let code = String(f.dropLast(6))
            var same = 0
            for table in tables {
                let url = folder.appendingPathComponent(f).appendingPathComponent(table)
                let (d, p) = load(url)
                errors += p
                let enTable = english[table] ?? [:]
                for k in enTable.keys.sorted() where d[k] == nil { errors.append("\(code) \(table): lacks \"\(k)\"") }
                for (k, e) in d.sorted(by: { $0.key < $1.key }) {
                    guard let en = enTable[k] else { errors.append("\(code) \(table):\(e.line): \"\(k)\" isn't in English"); continue }
                    if e.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        errors.append("\(code) \(table):\(e.line): \"\(k)\" is empty"); continue
                    }
                    if placeholders(e.value) != placeholders(en.value) {
                        errors.append("\(code) \(table):\(e.line): \"\(k)\": placeholders \(placeholders(e.value)) don't match the English \(placeholders(en.value))")
                    }
                    if edges(e.value) != edges(en.value) {
                        errors.append("\(code) \(table):\(e.line): \"\(k)\": keep the English's spaces at the start and end (English \(edges(en.value)), here \(edges(e.value)))")
                    }
                    if e.value == en.value, e.value.contains(where: \.isLetter) { same += 1 }
                }
            }
            let pluralURL = folder.appendingPathComponent(f).appendingPathComponent("Localizable.stringsdict")
            if !enPlural.isEmpty || FileManager.default.fileExists(atPath: pluralURL.path) {
                guard let plural = NSDictionary(contentsOf: pluralURL) as? [String: Any] else {
                    errors.append("\(code) Localizable.stringsdict: missing or malformed"); continue
                }
                if Set(plural.keys) != Set(enPlural.keys) {
                    errors.append("\(code) Localizable.stringsdict: keys \(Set(plural.keys).symmetricDifference(enPlural.keys).sorted()) differ from English")
                }
                for (k, v) in plural {
                    guard let entry = v as? [String: Any], entry["NSStringLocalizedFormatKey"] is String else {
                        errors.append("\(code) Localizable.stringsdict: \"\(k)\" needs an NSStringLocalizedFormatKey"); continue
                    }
                    for (variable, rule) in entry where variable != "NSStringLocalizedFormatKey" {
                        guard let forms = rule as? [String: Any], forms["other"] is String else {
                            errors.append("\(code) Localizable.stringsdict: \"\(k)\" → \(variable) needs an \"other\" form"); continue
                        }
                        for (form, text) in forms where !form.hasPrefix("NSStringFormat") {
                            if !["zero", "one", "two", "few", "many", "other"].contains(form) {
                                errors.append("\(code) Localizable.stringsdict: \"\(k)\" → \(variable) has a form \"\(form)\"")
                            }
                            if (text as? String)?.trimmingCharacters(in: .whitespaces).isEmpty ?? true {
                                errors.append("\(code) Localizable.stringsdict: \"\(k)\" → \(variable) → \(form) is empty")
                            }
                        }
                    }
                }
            }
            untranslated[code] = same
        }
        return (errors, untranslated)
    }

    func testEveryLanguageHasEnglishsKeysAndMatchingPlaceholders() {
        let (errors, untranslated) = Self.check()
        XCTAssertTrue(errors.isEmpty, "\(errors.count) problem(s) in the language files:\n" + errors.prefix(60).joined(separator: "\n"))
        let left = untranslated.filter { $0.value > 0 }.sorted { $0.key < $1.key }
        if !left.isEmpty {
            // A warning, not a failure: a line still in English shows in English.
            print("warning: still the same as the English: " + left.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
    }

    func testEveryLanguageHasItsFolderAndNoOthers() {
        let folders = Set(((try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []).filter { $0.hasSuffix(".lproj") })
        XCTAssertEqual(folders, Set(AppLanguage.all.map { "\($0.code).lproj" }))
        XCTAssertEqual(AppLanguage.all.count, 30)
        XCTAssertEqual(AppLanguage.all.first?.code, "en", "English is first")
        XCTAssertEqual(Set(AppLanguage.all.map(\.code)).count, 30)
        XCTAssertEqual(AppLanguage.all.filter(\.isRightToLeft).map(\.code).sorted(), ["ar", "fa", "ur"])
    }

    func testTheEnglishHasKeysAndCommentsForTranslators() throws {
        let text = try String(contentsOf: Self.folder.appendingPathComponent("en.lproj/Localizable.strings"), encoding: .utf8)
        let (entries, problems) = Self.parse(text)
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "\n"))
        XCTAssertGreaterThan(entries.count, 500, "the app's strings are in English")
        for e in entries { XCTAssertEqual(e.key, e.value, "English's value is its key: \(e.key)") }
        // Every entry has a comment just above it.
        let lines = text.components(separatedBy: "\n")
        for e in entries where e.line >= 2 {
            XCTAssertTrue(lines[e.line - 2].hasSuffix("*/"), "a comment for translators above \"\(e.key)\"")
        }
    }

    // MARK: The checker itself

    func testTheCheckerFindsWhatsWrong() {
        XCTAssertEqual(Self.placeholders("%@ passed you at %lld km/h"), [1: "object", 2: "integer"])
        XCTAssertEqual(Self.placeholders("%2$lld km/h: %1$@ passed you"), [1: "object", 2: "integer"])
        XCTAssertEqual(Self.placeholders("100%% effort"), [:])
        XCTAssertEqual(Self.placeholders("Ease the rest by 5% and finish within 5% of it"), [:], "a percent sign before a space isn't one")
        XCTAssertNotEqual(Self.placeholders("%@ passed you"), Self.placeholders("passed you"))
        let bad = Self.parse("/* a comment */\n\"one\" = \"un\";\n\"two\" = \"deux\"\n\"three\" \"trois\";\n")
        XCTAssertEqual(bad.entries.map(\.key), ["one", "two"])
        XCTAssertEqual(bad.problems.count, 2, "\(bad.problems)")
        XCTAssertEqual(Self.edges("%@ · %@ kg · "), ["", " "])
        XCTAssertNotEqual(Self.edges("%@ · %@ kg · "), Self.edges("%@ · %@ kg ·"), "a lost trailing space is caught")
        XCTAssertEqual(Self.edges(" · out"), [" ", ""])
        let escapes = Self.parse(#""a \"b\"\n" = "é";"#)
        XCTAssertEqual(escapes.entries.first?.key, "a \"b\"\n")
        XCTAssertEqual(escapes.entries.first?.value, "é")
    }

    // MARK: The languages and the rider's choice

    func testTheDevicesLanguageIsUsedWhenBikarHasIt() {
        XCTAssertEqual(AppLanguage.best(for: ["ja-JP", "en-GB"]).code, "ja")
        XCTAssertEqual(AppLanguage.best(for: ["zh-Hant-TW"]).code, "zh-Hant")
        XCTAssertEqual(AppLanguage.best(for: ["zh-HK"]).code, "zh-Hant")
        XCTAssertEqual(AppLanguage.best(for: ["zh-Hans-CN"]).code, "zh-Hans")
        XCTAssertEqual(AppLanguage.best(for: ["pt-PT"]).code, "pt-BR")
        XCTAssertEqual(AppLanguage.best(for: ["es-419"]).code, "es")
        XCTAssertEqual(AppLanguage.best(for: ["tl-PH"]).code, "fil")
        XCTAssertEqual(AppLanguage.best(for: ["cy-GB", "de-AT"]).code, "de", "the first one Bikar has")
        XCTAssertEqual(AppLanguage.best(for: ["cy-GB"]).code, "en", "else English")
        XCTAssertEqual(AppLanguage.named("PT-br")?.code, "pt-BR")
    }

    func testNumbersOrdinalsAndDatesFollowTheRidersLanguageNotTheDevices() {
        guard Localizer.shared.formatLocale == nil else { return }
        defer { Localizer.shared.resetForTests() }
        // Polish writes 10,9 km on any phone, a US one included: the language decides, not the device's region.
        Localizer.shared.language = AppLanguage.named("pl")!
        XCTAssertEqual(Format.distance(10_900, .metric), "10,9")
        XCTAssertEqual(Format.number(3.25, decimals: 2), "3,25")
        XCTAssertEqual(Format.ordinal(3), "3.")
        let november = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 14))!
        XCTAssertTrue(Format.date(november, date: .long).contains("listopada"), Format.date(november, date: .long))
        // German too, and its ordinal; Japanese dates.
        Localizer.shared.language = AppLanguage.named("de")!
        XCTAssertEqual(Format.distance(12_345, .metric), "12,3")
        XCTAssertEqual(Format.ordinal(2), "2.")
        Localizer.shared.language = AppLanguage.named("ja")!
        XCTAssertTrue(Format.date(november, date: .long).contains("11月14日"), Format.date(november, date: .long))
        // English keeps its own suffixes.
        Localizer.shared.language = .english
        XCTAssertEqual(Format.ordinal(22), "22nd")
    }

    func testANameInASentenceKeepsGermanNounsCapitalised() {
        defer { Localizer.shared.resetForTests() }
        Localizer.shared.language = AppLanguage.named("de")!
        XCTAssertEqual("Sitzende Kletterei".inSentence, "Sitzende Kletterei")
        Localizer.shared.language = .english
        XCTAssertEqual("Seated climb".inSentence, "seated climb")
        Localizer.shared.language = AppLanguage.named("tr")!
        XCTAssertEqual("TIRMANIŞ".inSentence, "tırmanış", "Turkish rules: I is ı")
    }

    func testFormatIsUnchangedUntilTheAppSetsALanguage() {
        // The CLI, the monitor and the tests: no language set, numbers in plain English form.
        guard Localizer.shared.formatLocale == nil else { return }
        XCTAssertEqual(Format.distance(12_345, .metric), "12.3")
        XCTAssertEqual(Format.clock(3725), "1:02:05")
        XCTAssertEqual(Format.gap(-12), "−12s")
        XCTAssertEqual(Format.ordinal(22), "22nd")
        XCTAssertEqual(Format.shortDistance(850, .metric), "850 m")
        XCTAssertEqual(tr("\(Format.integer(3)) riders"), "3 riders", "without the app's files, tr is the English")
    }
}
