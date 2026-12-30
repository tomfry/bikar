import Foundation

/// What a rebuild in Blender that failed is told as.
enum BuildReport {
    /// Nil if it worked: otherwise why, with the last thing the script or Blender said.
    static func failure(_ name: String, status: Int32, log: String) -> String? {
        guard status != 0 else { return nil }
        let lines = log.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // An error, if one's named; Blender often signs off politely after it.
        let said = lines.last { $0.localizedCaseInsensitiveContains("error") } ?? lines.last
        return "\(name) wasn't rebuilt (Tools/models/build.sh ended with \(status))" + (said.map { ": \($0.prefix(200))" } ?? "")
    }
}
