import Foundation
import Security

/// API keys and tokens live in the Keychain, not in UserDefaults.
enum Keychain {
    /// The app's own bundle ID (`BIKAR_BUNDLE_ID` in Config/Local.xcconfig), so a fork keeps its own items. The
    /// iPhone, iPad and Mac builds share one ID (no Catalyst prefix), so they find the same items.
    static let service = Bundle.main.bundleIdentifier ?? "org.bikar.app"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, _ account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        guard let value, !value.isEmpty, let data = value.data(using: .utf8) else {
            SecItemDelete(base as CFDictionary)
            return
        }
        // Update in place, and add only if it isn't there: deleting first would lose the old value (e.g. a rotated
        // Strava refresh token) if the add then failed.
        let update: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        let status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    enum Key {
        static let stravaClientID = "strava.clientid"
        static let stravaSecret = "strava.secret"
        static let stravaTokens = "strava.tokens"
        /// The rider's own intervals.icu API key and athlete ID (Services/IntervalsICU.swift).
        static let intervalsKey = "intervals.apikey"
        static let intervalsAthlete = "intervals.athlete"
        /// The rider's TrainingPeaks sign-in, as JSON (`TrainingPeaks.Tokens`: Services/TrainingPeaksService.swift).
        static let trainingPeaksTokens = "trainingpeaks.tokens"
    }
}
