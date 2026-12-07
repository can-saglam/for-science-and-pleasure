import Foundation

/// Debug builds only: once the app has run on demo data (CWG_SKIP_AUTH),
/// Siri and Shortcuts read that library as if signed in, so the intent
/// tests run on a simulator with no account. Release builds never see it.
enum DemoLibrary {
    private static let key = "cwgDemoLibrary"

    static var on: Bool {
        #if DEBUG
        UserDefaults(suiteName: SharedInbox.groupID)?.bool(forKey: key) ?? false
        #else
        false
        #endif
    }

    static func mark() {
        #if DEBUG
        UserDefaults(suiteName: SharedInbox.groupID)?.set(true, forKey: key)
        #endif
    }
}
