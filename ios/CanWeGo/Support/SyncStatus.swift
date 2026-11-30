import Foundation
import Network
import Observation
import SwiftData

/// Observable mirror of the sync engine's state, for the UI: the first-pull
/// loading screen, pull-to-refresh, "Last synced" in Settings, and the
/// stale-sync banner on the library.
@Observable
final class SyncStatus {
    static let shared = SyncStatus()

    var syncing = false
    var lastSyncedAt: Date?
    /// Why the last sync round failed, if it did — shown on the stale
    /// banner and in Settings so a broken sync is never invisible.
    var problem: SyncProblem?

    /// Whether the phone currently has a route to the internet. Offline is
    /// a normal state and never a warning; "online but not syncing" is.
    var online = true
    /// The banner is dismissible, but it comes back after a day of the same.
    var staleBannerDismissedAt: Date?

    /// A day without a successful sync while the phone has been online is
    /// the signal something is wrong on our side (a dead session, a broken
    /// build, the server) — not a tunnel or a flight. Never fires before the
    /// first pull, which has its own loading screen.
    var isStale: Bool {
        guard online, !updateRequired, let last = lastSyncedAt else { return false }
        guard Date.now.timeIntervalSince(last) > 24 * 3600 else { return false }
        if let dismissed = staleBannerDismissedAt,
           Date.now.timeIntervalSince(dismissed) < 24 * 3600 {
            return false
        }
        return true
    }

    @ObservationIgnored
    private let monitor = NWPathMonitor()

    /// The server says this build is too old to sync (`app_config.min_build`).
    /// While true, the app shows the update screen and every write path
    /// stays offline — a stale client must never push stale rows.
    var updateRequired = false
    /// Where the update button goes: TestFlight during beta, the App Store
    /// listing later. Server-provided so the switch needs no release.
    var storeURL: URL?

    /// False until this account's first successful pull on this install —
    /// again after sign-out, and briefly while a library is being replaced.
    var hasSyncedOnce: Bool { lastSyncedAt != nil }

    /// Set (to the new group's name) when a sync found the account in a
    /// different group and replaced the library mid-session — someone
    /// joined or left from another device. ContentView shows it once.
    var librarySwappedTo: String?

    private init() {
        let defaults = UserDefaults(suiteName: SharedInbox.groupID) ?? .standard
        lastSyncedAt = defaults.object(forKey: "supabaseLastSyncAt") as? Date
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.online = up }
        }
        monitor.start(queue: DispatchQueue(label: "cwg.netpath", qos: .utility))
    }
}

/// A sync failure in two registers: `message` is a sentence for the banner
/// ("Changes on this phone haven't reached the server yet."), `detail` is
/// the raw evidence for Settings (`Push failed (400): {"code":"PGRST102"…`).
/// Nobody should ever read JSON off a banner.
struct SyncProblem: Error, Equatable {
    var message: String
    var detail: String?
    /// HTTP status when the server itself answered; 0 for network trouble.
    var status = 0

    /// A 400/403/409/422 means the *payload* was refused — the one class of
    /// failure that retrying can't fix and that may be one row's fault. 403
    /// is RLS: a row that belongs to a group this account isn't in (left
    /// behind by a membership change) must not block everything else.
    var rowRejected: Bool { [400, 403, 409, 422].contains(status) }

    /// Refused for a free-plan limit (the daily adds, a full category):
    /// the row's own fault, and fine again tomorrow or with Plus.
    var isLimit: Bool { detail.map { $0.contains("daily_full") || $0.contains("category_full") } ?? false }

    /// Translates whatever the engine threw into something a person can act on.
    init(_ error: Error) {
        if let problem = error as? SyncProblem {
            self = problem
            return
        }
        if let auth = error as? SupabaseAuth.AuthError {
            self.init(
                message: auth.status == 0 && auth.message == "Signed out."
                    ? "You\u{2019}ve been signed out. Sign in again from Settings."
                    : "Couldn\u{2019}t confirm who you are. Try signing in again.",
                detail: auth.message,
                status: auth.status
            )
            return
        }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                self.init(message: "No internet connection.", detail: url.localizedDescription)
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                self.init(message: "Couldn\u{2019}t reach the server. It may be down for a moment.", detail: url.localizedDescription)
            default:
                self.init(message: "Couldn\u{2019}t reach the server.", detail: url.localizedDescription)
            }
            return
        }
        if error is DecodingError || error is EncodingError {
            self.init(message: "The server sent something this version doesn\u{2019}t understand.", detail: String(describing: error))
            return
        }
        self.init(message: "Couldn\u{2019}t sync just now. We\u{2019}ll try again.", detail: error.localizedDescription)
    }

    init(message: String, detail: String? = nil, status: Int = 0) {
        self.message = message
        self.detail = detail
        self.status = status
    }
}

extension ModelContext {
    /// Saves, or says so on the sync banner: a change that didn't save is
    /// on screen but not on disk, and won't sync.
    func saveOrReport() {
        do {
            try save()
        } catch {
            print("[store] save failed: \(error)")
            SyncStatus.shared.problem = SyncProblem(
                message: "Couldn\u{2019}t save your last change. Try it again.",
                detail: String(describing: error)
            )
        }
    }
}
