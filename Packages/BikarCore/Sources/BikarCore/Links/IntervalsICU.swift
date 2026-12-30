import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// intervals.icu, the training log many riders keep: Bikar sends it rides as FIT files and can fetch the workouts
/// planned on its calendar.
///
/// A rider connects with their own API key and athlete ID (intervals.icu › Settings › Developer Settings), which the
/// app keeps in the Keychain. Nothing goes through Bikar: the app talks to intervals.icu itself, with HTTP Basic auth
/// (user `API_KEY`, password the key), as its API documentation (intervals.icu/api/v1/docs) says.
///
/// This is the part that can be tested without a network: the requests, what the replies mean, and turning a planned
/// workout into one of Bikar's. The network is a `Transport`: the app's is URLSession, tests hand in their own.
public enum IntervalsICU {
    public static let site = URL(string: "https://intervals.icu")!
    /// Where a rider finds their API key and athlete ID (under Developer Settings).
    public static let settingsPage = URL(string: "https://intervals.icu/settings")!

    /// The page of an uploaded activity.
    public static func activityPage(_ id: String) -> URL? {
        guard id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), !id.isEmpty else { return nil }
        return URL(string: "https://intervals.icu/activities/\(id)")
    }

    // MARK: Credentials

    /// A rider's API key and athlete ID, checked for shape (not yet against intervals.icu: `Client.athlete` does that).
    public struct Credentials: Equatable, Sendable {
        public let apiKey: String
        public let athleteID: String

        public init?(apiKey: String, athleteID: String) {
            guard let key = IntervalsICU.apiKey(apiKey), let id = IntervalsICU.athleteID(athleteID) else { return nil }
            self.apiKey = key
            self.athleteID = id
        }

        /// HTTP Basic: the user is the word `API_KEY`, the password the rider's key.
        public var authorization: String { "Basic " + Data("API_KEY:\(apiKey)".utf8).base64EncodedString() }
    }

    /// A pasted API key, trimmed, or nil if it can't be one: 8 to 200 visible ASCII characters, no spaces.
    public static func apiKey(_ typed: String) -> String? {
        let s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...200).contains(s.count), s.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else { return nil }
        return s
    }

    /// A typed athlete ID as the API wants it, "i12345" (as intervals.icu shows it), from "i12345", "I12345" or
    /// "12345"; nil for anything else.
    public static func athleteID(_ typed: String) -> String? {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("i") { s.removeFirst() }
        guard (1...12).contains(s.count), s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return "i" + s
    }

    // MARK: Requests

    /// A request to the API: `path` under `/api/v1/athlete/<id>`, with the rider's key.
    public static func request(_ path: String, query: [(String, String)] = [], credentials: Credentials, base: URL = site,
                               timeout: TimeInterval = 30) -> URLRequest {
        var root = base.absoluteString
        while root.hasSuffix("/") { root.removeLast() }
        var s = root + "/api/v1/athlete/\(credentials.athleteID)" + path
        if !query.isEmpty { s += "?" + query.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&") }
        var r = URLRequest(url: URL(string: s)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.setValue(credentials.authorization, forHTTPHeaderField: "Authorization")
        r.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    /// The rider's athlete record: the check that the key and ID work, and the name to show.
    public static func athleteRequest(_ c: Credentials, base: URL = site) -> URLRequest { request("", credentials: c, base: base) }

    /// A ride, as a FIT file, uploaded as a new activity. `externalID` is the ride's own ID, so intervals.icu knows where
    /// it came from.
    public static func uploadRequest(fit: Data, fileName: String, name: String, description: String, externalID: String,
                                     credentials c: Credentials, base: URL = site,
                                     boundary: String = "bikar-\(UUID().uuidString)") -> URLRequest {
        var r = request("/activities", query: [("name", name), ("description", description), ("device_name", "Bikar"),
                                                ("external_id", externalID)], credentials: c, base: base, timeout: 60)
        r.httpMethod = "POST"
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        let safeName = String(fileName.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") ? $0 : "-" })
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(fit)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        r.httpBody = body
        return r
    }

    /// The planned workouts from `first` to `last` (local days, both included), each with its file as `.zwo`.
    public static func eventsRequest(first: String, last: String, credentials c: Credentials, base: URL = site) -> URLRequest {
        request("/events", query: [("oldest", first), ("newest", last), ("category", "WORKOUT"), ("ext", "zwo")], credentials: c, base: base)
    }

    /// One planned workout as a `.zwo` file, for an event that came without its file.
    public static func downloadRequest(eventID: Int, credentials c: Credentials, base: URL = site) -> URLRequest {
        request("/events/\(eventID)/download.zwo", credentials: c, base: base)
    }

    /// A local day as the API writes it: "2026-11-18". In the Gregorian calendar whatever the device's is (Thailand's
    /// Buddhist year 2569 is 2026), in the given calendar's time zone.
    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let d = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", d.year ?? 2000, d.month ?? 1, d.day ?? 1)
    }

    /// Percent-encoding for a query: everything but letters, digits and `-._~`, so a `+` or `&` in a ride's name stays
    /// itself.
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    // MARK: Replies

    /// An ID the API may write as a string or a number.
    struct LenientID: Decodable {
        let value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { value = s } else { value = String(try c.decode(Int64.self)) }
        }
    }

    public struct Athlete: Decodable, Sendable, Equatable {
        public let id: String?
        public let name: String?
        enum CodingKeys: String, CodingKey { case id, name }
        public init(id: String?, name: String?) { self.id = id; self.name = name }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(LenientID.self, forKey: .id))?.value
            name = try? c.decodeIfPresent(String.self, forKey: .name)
        }
    }

    /// What an upload made: the new activity's ID (the first, if a file made several).
    public struct Upload: Decodable, Sendable {
        public let activityID: String?
        enum CodingKeys: String, CodingKey { case id, activities }
        struct Activity: Decodable { let id: LenientID? }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let first = (try? c.decodeIfPresent([Activity].self, forKey: .activities))??.first?.id?.value
            activityID = first ?? (try? c.decodeIfPresent(LenientID.self, forKey: .id))??.value
        }
    }

    /// A calendar event: only what Bikar uses of a planned workout.
    public struct Event: Decodable, Sendable, Equatable {
        public let id: Int
        public let startDateLocal: String?
        public let category: String?
        public let type: String?
        public let name: String?
        public let description: String?
        public let movingTime: Int?
        public let workoutFilename: String?
        public let workoutFileBase64: String?

        enum CodingKeys: String, CodingKey {
            case id, category, type, name, description
            case startDateLocal = "start_date_local", movingTime = "moving_time"
            case workoutFilename = "workout_filename", workoutFileBase64 = "workout_file_base64"
        }

        public init(id: Int, startDateLocal: String?, category: String? = "WORKOUT", type: String? = "Ride", name: String?,
                    description: String? = nil, movingTime: Int? = nil, workoutFilename: String? = nil, workoutFileBase64: String? = nil) {
            self.id = id
            self.startDateLocal = startDateLocal
            self.category = category
            self.type = type
            self.name = name
            self.description = description
            self.movingTime = movingTime
            self.workoutFilename = workoutFilename
            self.workoutFileBase64 = workoutFileBase64
        }

        /// The local day it's planned for: "2026-11-18".
        public var day: String { String((startDateLocal ?? "").prefix(10)) }
        /// A planned bike workout (not a run, a swim, a note or a race).
        public var isRide: Bool {
            guard category?.uppercased() == "WORKOUT" else { return false }
            guard let type, !type.isEmpty else { return true }
            return type.hasSuffix("Ride") && type != "EBikeRide"
        }
        /// The `.zwo` file that came with it, if it did.
        public var zwo: Data? { workoutFileBase64.flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) } }
    }

    /// A workout planned on the rider's calendar, as one of Bikar's.
    public struct Planned: Sendable, Identifiable, Equatable {
        public let eventID: Int
        /// The local day it's planned for: "2026-11-18".
        public let day: String
        public let workout: Workout
        public var id: Int { eventID }
    }

    /// The workout an event plans, from its `.zwo` file. Its ID comes from the event (`icu-<event>`), so fetching the
    /// calendar again replaces it rather than adding another.
    public static func planned(_ event: Event, zwo: Data, ftp: Double) throws -> Planned {
        let read = try WorkoutImport.read(zwo, filename: "workout.zwo", ftp: ftp)
        let name = (event.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? read.name
        let said = (event.description?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : String($0.prefix(400)) }
        let w = Workout(id: "icu-\(event.id)", name: String(name.prefix(60)), focus: .mixed, summary: "", steps: read.steps,
                        origin: .imported, note: said ?? read.note)
        return Planned(eventID: event.id, day: event.day, workout: w.described())
    }

    /// Workouts Bikar keeps from intervals.icu have IDs that start with this.
    public static let workoutPrefix = "icu-"

    // MARK: Failures

    public enum Failure: Error, Equatable, LocalizedError, Sendable {
        case notSetUp, refusedKey, noSuchAthlete, offline, http(Int, String), unreadable

        public var errorDescription: String? {
            switch self {
            case .notSetUp:
                tr("Add your intervals.icu API key and athlete ID first.",
                   comment: "intervals.icu settings: error when Connect is tapped with a field empty or malformed.")
            case .refusedKey:
                tr("intervals.icu didn't accept that API key. Copy it again from Settings › Developer Settings on intervals.icu.",
                   comment: "intervals.icu: error when the site refuses the rider's API key. 'Settings › Developer Settings' is a page on intervals.icu (keep it in English).")
            case .noSuchAthlete:
                tr("intervals.icu doesn't know that athlete ID. It's on the same page as the API key, and starts with i.",
                   comment: "intervals.icu: error when the athlete ID is wrong. 'i' is the letter the ID starts with.")
            case .offline:
                tr("Bikar couldn't reach intervals.icu. Check your connection and try again.",
                   comment: "intervals.icu: error when the network fails.")
            case .http(let code, let why):
                why.isEmpty
                    ? tr("intervals.icu said \(code).", comment: "intervals.icu: error with only an HTTP status. %lld is the status code (e.g. 500).")
                    : tr("intervals.icu said \(code): \(why)", comment: "intervals.icu: error from the site. %1$lld is the HTTP status code, %2$@ the site's own message (in English).")
            case .unreadable:
                tr("intervals.icu sent something Bikar couldn't read. Try again shortly.",
                   comment: "intervals.icu: error when the reply can't be read.")
            }
        }
    }

    /// What a reply that wasn't a success means. Its message is shown as intervals.icu wrote it (`{"error": "…"}`, or
    /// the start of the text), never the request.
    public static func failure(status: Int, body: Data) -> Failure {
        switch status {
        case 401, 403: return .refusedKey
        case 404: return .noSuchAthlete
        default:
            struct Reply: Decodable { let error: String?; let message: String? }
            let reply = try? JSONDecoder().decode(Reply.self, from: body)
            let text = reply?.error ?? reply?.message
                ?? (body.first == UInt8(ascii: "<") ? nil : String(data: body.prefix(200), encoding: .utf8))
            return .http(status, (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: Talking to it

    /// Sends a request and gives back the body and the status.
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public struct Client: Sendable {
        public var credentials: Credentials
        public var base: URL
        public var transport: Transport

        public init(credentials: Credentials, base: URL = IntervalsICU.site, transport: @escaping Transport) {
            self.credentials = credentials
            self.base = base
            self.transport = transport
        }

        /// The rider's athlete record, or why it can't be had (a wrong key or ID).
        public func athlete() async throws -> Athlete {
            let data = try await send(IntervalsICU.athleteRequest(credentials, base: base))
            guard let a = try? JSONDecoder().decode(Athlete.self, from: data) else { throw Failure.unreadable }
            return a
        }

        /// Uploads a FIT file and returns the new activity's ID.
        public func upload(fit: Data, fileName: String, name: String, description: String, externalID: String) async throws -> String {
            let r = IntervalsICU.uploadRequest(fit: fit, fileName: fileName, name: name, description: description,
                                               externalID: externalID, credentials: credentials, base: base)
            let data = try await send(r)
            guard let id = (try? JSONDecoder().decode(Upload.self, from: data))?.activityID, !id.isEmpty else { throw Failure.unreadable }
            return id
        }

        /// The bike workouts planned from `first` to `last` (local days, both included), in date order, and how many
        /// couldn't be read as a workout (one made only of heart-rate targets, say).
        public func planned(first: String, last: String, ftp: Double) async throws -> (workouts: [Planned], skipped: Int) {
            let data = try await send(IntervalsICU.eventsRequest(first: first, last: last, credentials: credentials, base: base))
            guard let events = try? JSONDecoder().decode([Event].self, from: data) else { throw Failure.unreadable }
            var out: [Planned] = [], skipped = 0
            for e in events where e.isRide {
                var file = e.zwo
                if file == nil { file = try? await send(IntervalsICU.downloadRequest(eventID: e.id, credentials: credentials, base: base)) }
                guard let file, let p = try? IntervalsICU.planned(e, zwo: file, ftp: ftp) else { skipped += 1; continue }
                out.append(p)
            }
            return (out.sorted { ($0.day, $0.eventID) < ($1.day, $1.eventID) }, skipped)
        }

        private func send(_ r: URLRequest) async throws -> Data {
            let data: Data, status: Int
            do {
                (data, status) = try await transport(r)
            } catch {
                throw Failure.offline
            }
            guard (200...299).contains(status) else { throw IntervalsICU.failure(status: status, body: data) }
            return data
        }
    }
}
