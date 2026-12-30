import Foundation
import BikarCore

/// What stops a command, in words.
struct ToolFailure: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

/// A command's options, read strictly: a misspelt one, one without its value or one given twice stops the command before it
/// signs or joins anything.
struct Options {
    private var values: [String: String] = [:]
    private var flags: Set<String> = []
    private(set) var positional: [String] = []

    /// `values` take a value, `flags` don't, and up to `positional` other words are allowed.
    init(_ args: [String], values known: Set<String> = [], flags knownFlags: Set<String> = [], positional most: Int = 0) throws {
        var i = 0
        while i < args.count {
            let a = args[i]
            if known.contains(a) {
                guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else { throw ToolFailure("\(a) needs a value.") }
                guard values[a] == nil else { throw ToolFailure("\(a) is given twice.") }
                values[a] = args[i + 1]
                i += 2
            } else if knownFlags.contains(a) {
                flags.insert(a)
                i += 1
            } else {
                guard !a.hasPrefix("-"), positional.count < most else { throw ToolFailure("\"\(a)\" isn't an option this command takes.") }
                positional.append(a)
                i += 1
            }
        }
    }

    subscript(_ name: String) -> String? { values[name] }
    func has(_ flag: String) -> Bool { flags.contains(flag) }

    /// A whole number within `range`, or nil if the option isn't given.
    func whole(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let v = values[name] else { return nil }
        guard let n = Int(v), range.contains(n) else {
            throw ToolFailure("\(name) takes a whole number from \(range.lowerBound) to \(range.upperBound), not \"\(v)\".")
        }
        return n
    }

    /// A number, nothing below nought, or nil if the option isn't given.
    func number(_ name: String) throws -> Double? {
        guard let v = values[name] else { return nil }
        guard let n = Double(v), n.isFinite, n >= 0 else { throw ToolFailure("\(name) takes a number, not \"\(v)\".") }
        return n
    }

    /// `--network main|test`: the main network unless it's given.
    func network() throws -> String {
        switch values["--network"] {
        case nil, "main": return BikarNetwork.main
        case "test": return BikarNetwork.test
        case let v?: throw ToolFailure("--network takes main or test, not \"\(v)\".")
        }
    }

    /// `--seed host:port,…`.
    func seeds() throws -> [Endpoint] {
        try (values["--seed"] ?? "").split(separator: ",").map {
            guard let e = Endpoint(String($0)) else { throw ToolFailure("--seed takes addresses as host:port, not \"\($0)\".") }
            return e
        }
    }
}
