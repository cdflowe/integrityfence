import Foundation
@preconcurrency import FirebaseCore

// MARK: - Firebase Config Store
// Allows users to import a GoogleService-Info.plist at runtime
// so Firebase can be configured without bundling the plist in Xcode.
// Sensitive values (API key, App ID) stored in Keychain, not UserDefaults.

enum FirebaseConfigStore {

    private static let keychainPrefix = "fb_"

    // Required Firebase options
    private static let fields = [
        "GOOGLE_APP_ID",        // e.g. "1:123456789:ios:abcdef"
        "GCM_SENDER_ID",        // e.g. "123456789"
        "API_KEY",              // e.g. "AIza..."
        "PROJECT_ID",           // e.g. "my-fence-app"
        "BUNDLE_ID",            // e.g. "com.integrityfence.app"
        "STORAGE_BUCKET",       // e.g. "my-fence-app.appspot.com"
        "DATABASE_URL",         // optional
    ]

    /// Check if user has imported a Firebase config
    static var hasConfig: Bool {
        // Check Keychain first, fall back to legacy UserDefaults
        KeychainHelper.load(forKey: "\(keychainPrefix)GOOGLE_APP_ID") != nil ||
        UserDefaults.standard.string(forKey: "firebase_config_GOOGLE_APP_ID") != nil
    }

    /// Parse a GoogleService-Info.plist file and store its values
    static func importPlist(from url: URL) -> Bool {
        guard url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }

        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }

        // Validate required fields
        guard let appID = plist["GOOGLE_APP_ID"] as? String, !appID.isEmpty,
              let gcmSender = plist["GCM_SENDER_ID"] as? String, !gcmSender.isEmpty,
              let apiKey = plist["API_KEY"] as? String, !apiKey.isEmpty,
              let projectID = plist["PROJECT_ID"] as? String, !projectID.isEmpty
        else { return false }

        // Store all fields in Keychain
        for field in fields {
            if let value = plist[field] {
                KeychainHelper.save("\(value)", forKey: "\(keychainPrefix)\(field)")
            }
        }

        // Clean up any legacy UserDefaults entries
        for field in fields {
            UserDefaults.standard.removeObject(forKey: "firebase_config_\(field)")
        }

        return true
    }

    /// Build FirebaseOptions from stored config
    static func loadOptions() -> FirebaseOptions? {
        // Don't load if user explicitly disconnected
        if UserDefaults.standard.bool(forKey: "crew_disconnected") { return nil }

        guard let appID = stored("GOOGLE_APP_ID"),
              let gcmSender = stored("GCM_SENDER_ID")
        else { return nil }

        let options = FirebaseOptions(googleAppID: appID, gcmSenderID: gcmSender)
        options.apiKey = stored("API_KEY")
        options.projectID = stored("PROJECT_ID")
        options.bundleID = stored("BUNDLE_ID") ?? Bundle.main.bundleIdentifier ?? ""
        options.storageBucket = stored("STORAGE_BUCKET")
        options.databaseURL = stored("DATABASE_URL")

        return options
    }

    /// Configure Firebase at runtime with stored config (call after importing plist)
    static func configureFirebase() -> Bool {
        guard FirebaseApp.app() == nil else { return true }
        guard let options = loadOptions() else { return false }
        FirebaseApp.configure(options: options)
        return FirebaseApp.app() != nil
    }

    /// Remove stored Firebase config
    static func removeConfig() {
        for field in fields {
            KeychainHelper.delete(forKey: "\(keychainPrefix)\(field)")
            // Also clean legacy UserDefaults
            UserDefaults.standard.removeObject(forKey: "firebase_config_\(field)")
        }
    }

    /// Get the stored project ID for display
    static var projectID: String? {
        stored("PROJECT_ID")
    }

    private static func stored(_ field: String) -> String? {
        // Check Keychain first, fall back to legacy UserDefaults for migration
        if let val = KeychainHelper.load(forKey: "\(keychainPrefix)\(field)"), !val.isEmpty {
            return val
        }
        // Migrate from UserDefaults to Keychain
        if let legacy = UserDefaults.standard.string(forKey: "firebase_config_\(field)"), !legacy.isEmpty {
            KeychainHelper.save(legacy, forKey: "\(keychainPrefix)\(field)")
            UserDefaults.standard.removeObject(forKey: "firebase_config_\(field)")
            return legacy
        }
        return nil
    }
}
