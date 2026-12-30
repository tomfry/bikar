import Foundation

/// Numbers, times and distances as riders read them: in the rider's language and locale (`12,5 km` in German,
/// `١٢٫٥` in Arabic) once the app has set one (`Localizer`), and in plain English form until then (the CLI, the monitor
/// and the tests). Never for anything that goes into an ID, a file or the wire.
public enum Format {
    /// The locale to write numbers in, or nil for the plain `%f` writing.
    private static var locale: Locale? { Localizer.shared.formatLocale }

    /// `value` with `decimals` places, no thousands separators.
    public static func number(_ value: Double, decimals: Int = 0) -> String {
        let v = value.isFinite ? value : 0
        guard let locale else { return String(format: "%.\(max(decimals, 0))f", v) }
        return v.formatted(.number.precision(.fractionLength(max(decimals, 0))).grouping(.never).locale(locale))
    }

    /// A whole number, no thousands separators.
    public static func integer(_ n: Int) -> String {
        guard let locale else { return String(n) }
        return n.formatted(.number.grouping(.never).locale(locale))
    }

    /// Two digits, zero-padded: the minutes and seconds of a clock.
    private static func twoDigits(_ n: Int) -> String {
        guard let locale else { return String(format: "%02d", n) }
        return n.formatted(.number.grouping(.never).precision(.integerLength(2...)).locale(locale))
    }

    /// The nearest whole number. Figures can come from other riders, so one that isn't a number is 0, and an absurd one is
    /// kept to what an `Int` holds, never a trap.
    private static func whole(_ x: Double) -> Int { x.isFinite ? Int(x.rounded().clamped(-1e12, 1e12)) : 0 }

    public static func clock(_ seconds: Double) -> String {
        // Times can come from other riders: a non-finite or absurd one shows as 0, never stops the app.
        let s = seconds.isFinite && seconds < 1e9 ? Int(max(seconds, 0).rounded()) : 0
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? "\(integer(h)):\(twoDigits(m)):\(twoDigits(sec))" : "\(integer(m)):\(twoDigits(sec))"
    }

    public static func distance(_ metres: Double, _ units: Units, decimals: Int = 1) -> String {
        number(units == .metric ? metres / 1000 : metres / 1609.344, decimals: decimals)
    }

    public static func distanceUnit(_ units: Units) -> String {
        units == .metric ? tr("km", comment: "Unit: kilometres, after a distance. Keep it as short as your language writes it.")
            : tr("mi", comment: "Unit: miles, after a distance. Keep it as short as your language writes it.")
    }

    public static func shortDistance(_ metres: Double, _ units: Units) -> String {
        if units == .metric {
            return metres < 1000 ? metresText(whole(metres / 10) * 10)
                : tr("\(number(metres / 1000, decimals: 1)) km", comment: "A distance in kilometres: %@ is the number (12.5).")
        }
        let miles = metres / 1609.344
        return miles < 0.2 ? tr("\(integer(whole(metres * 1.09361 / 10) * 10)) yd", comment: "A distance in yards: %@ is the number.")
            : tr("\(number(miles, decimals: 1)) mi", comment: "A distance in miles: %@ is the number (7.8).")
    }

    private static func metresText(_ m: Int) -> String {
        tr("\(integer(m)) m", comment: "A distance or height in metres: %@ is the number.")
    }

    public static func speed(_ mps: Double, _ units: Units) -> String {
        number(units == .metric ? mps * 3.6 : mps * 2.23694, decimals: 1)
    }

    public static func speedUnit(_ units: Units) -> String {
        units == .metric ? tr("km/h", comment: "Unit: kilometres an hour, after a speed. Short.")
            : tr("mph", comment: "Unit: miles an hour, after a speed. Short.")
    }

    public static func elevation(_ metres: Double, _ units: Units) -> String {
        units == .metric ? metresText(whole(metres))
            : tr("\(integer(whole(metres * 3.28084))) ft", comment: "A height in feet: %@ is the number.")
    }

    public static func gap(_ seconds: Double) -> String {
        let s = whole(abs(seconds))
        let sign = seconds >= 0 ? "+" : "−"
        return s >= 60 ? "\(sign)\(integer(s / 60)):\(twoDigits(s % 60))"
            : tr("\(sign)\(integer(s))s", comment: "A time gap in seconds, on the ride screen: %@ is the signed number (+12, −3). Very short.")
    }

    /// A file's size (1.2 MB, 1,2 Mo) in the rider's language: `ByteCountFormatter` would follow the device's.
    public static func bytes(_ count: Int) -> String {
        Int64(count).formatted(.byteCount(style: .file).locale(locale ?? .current))
    }

    /// A date (and time) in the rider's language: `date.formatted(date:time:)` would follow the device's.
    public static func date(_ d: Date, date: Date.FormatStyle.DateStyle = .abbreviated, time: Date.FormatStyle.TimeStyle = .omitted) -> String {
        d.formatted(Date.FormatStyle(date: date, time: time).locale(locale ?? .current))
    }

    /// A date in a style of your own, in the rider's language: `Format.date(d, .dateTime.weekday(.wide).day())`.
    public static func date(_ d: Date, _ style: Date.FormatStyle) -> String {
        d.formatted(style.locale(locale ?? .current))
    }

    /// "in 5 minutes", "2 days ago", in the rider's language.
    public static func relative(_ d: Date) -> String {
        d.formatted(Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide).locale(locale ?? .current))
    }

    // The coach's and the riders' spoken words stay English for now, as their voices are English.

    public static func spokenSeconds(_ seconds: Double) -> String {
        let s = whole(seconds)
        if s < 60 { return s == 1 ? "1 second" : "\(s) seconds" }
        let m = s / 60, r = s % 60
        let mins = m == 1 ? "a minute" : "\(m) minutes"
        return r == 0 ? mins : "\(mins) \(r)"
    }

    public static func spokenDistance(_ metres: Double, _ units: Units) -> String {
        if units == .metric {
            if metres < 1000 { return "\(max(whole(metres / 50) * 50, 50)) metres" }
            let km = metres / 1000
            return km < 10 ? String(format: "%.1f kilometres", km) : "\(whole(km)) kilometres"
        }
        let miles = metres / 1609.344
        return miles < 0.3 ? "\(max(whole(metres * 1.09361 / 50) * 50, 50)) yards" : String(format: "%.1f miles", miles)
    }

    /// 1st, 2nd, 3rd in English; 1., 1er, 1º, 第1… in the rider's language.
    public static func ordinal(_ n: Int) -> String {
        if let locale, Localizer.shared.language.code != "en" {
            return Localizer.shared.ordinal(n, locale: locale)
        }
        let suffix: String
        switch (n % 10, n % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(integer(n))\(suffix)"
    }

    /// The English ordinal, always (logs, the CLI, anything that isn't read in the rider's language).
    public static func englishOrdinal(_ n: Int) -> String {
        let suffix: String
        switch (n % 10, n % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return "\(n)\(suffix)"
    }
}
