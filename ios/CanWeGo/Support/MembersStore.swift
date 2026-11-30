import Foundation
import Observation

/// Display names for the people in your library — "Added by Can",
/// "Edited by Joyce" — cached in the App Group so they survive offline.
///
/// Names come from `profiles` (RLS: your group only), keyed by user id.
/// Rows saved before Phase 1b only carry an email; for those the bit before
/// the @ is shown, so nothing ever renders as a raw address.
@Observable
@MainActor
final class MembersStore {
    static let shared = MembersStore()

    private static let profilesCacheKey = "profileNames"

    /// user id (lowercased uuid string) → display name.
    private(set) var namesByUser: [String: String]

    private init() {
        let defaults = UserDefaults(suiteName: SharedInbox.groupID) ?? .standard
        namesByUser = defaults.dictionary(forKey: Self.profilesCacheKey) as? [String: String] ?? [:]
    }

    /// Forgets every name: for a deleted account.
    func clear() {
        namesByUser = [:]
        (UserDefaults(suiteName: SharedInbox.groupID) ?? .standard).removeObject(forKey: Self.profilesCacheKey)
    }

    /// Who saved an item: profile name when the row carries a user id,
    /// otherwise derived from the legacy email. Nil when there's neither.
    func saverName(for item: Item) -> String? {
        if let id = item.createdBy, let name = name(forUser: id) { return name }
        // Blank once the saver deleted their account.
        if let email = item.addedByEmail, !email.isEmpty { return name(for: email) }
        return nil
    }

    /// Someone else's save on a shared list: what to ask before deleting
    /// it for everyone. Nil for your own saves, or on a list of one.
    func deleteQuestion(for item: Item) -> String? {
        let people = GroupStore.shared.card?.members.count ?? 1
        guard people > 1 else { return nil }
        let mine = (item.createdBy != nil && item.createdBy == SupabaseAuth.shared.userId)
            || (item.createdBy == nil && item.addedByEmail != nil
                && item.addedByEmail == SupabaseAuth.shared.email)
        guard !mine, let who = saverName(for: item) else { return nil }
        return "\(who) saved this. Delete it for \(people > 2 ? "everyone" : "both of you")?"
    }

    /// Fallback for legacy email-only rows: the bit before the @, capitalised.
    func name(for email: String) -> String {
        String(email.split(separator: "@").first ?? "").capitalized
    }

    /// Display name for a user id, or nil when we don't know them (yet).
    func name(forUser id: UUID) -> String? {
        let name = namesByUser[id.uuidString.lowercased()]
        return (name?.isEmpty == false) ? name : nil
    }

    func refresh() async {
        guard SupabaseAuth.shared.signedIn else { return }
        struct Row: Decodable {
            let user_id: UUID
            let display_name: String?
        }
        guard let rows: [Row] = await fetch(table: "profiles", select: "user_id,display_name"),
              !rows.isEmpty else { return }
        let fresh = Dictionary(
            rows.map { ($0.user_id.uuidString.lowercased(), $0.display_name ?? "") },
            uniquingKeysWith: { first, _ in first }
        )
        guard fresh != namesByUser else { return }
        namesByUser = fresh
        (UserDefaults(suiteName: SharedInbox.groupID) ?? .standard).set(namesByUser, forKey: Self.profilesCacheKey)
    }

    /// Writes the signed-in user's display name — but only into an empty
    /// slot. Apple hands over the full name exactly once (the first
    /// authorisation, never again), so it's persisted immediately after
    /// sign-in; a name already chosen in-app must not be overwritten by it.
    /// Returns the name now on record, whichever it is.
    @discardableResult
    func claimDisplayName(_ proposed: String) async -> String? {
        // Capped like the server's check constraint (24 code points).
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines).cappedScalars(24)
        guard !name.isEmpty, let uid = SupabaseAuth.shared.userId,
              let token = try? await SupabaseAuth.shared.validToken() else { return nil }
        let key = uid.uuidString.lowercased()

        // Fresh read rather than the cache: the cache may be another device's.
        struct Row: Decodable { let display_name: String? }
        var read = URLRequest(url: SupabaseAuth.baseURL.appending(path: "rest/v1/profiles")
            .appending(queryItems: [.init(name: "select", value: "display_name"), .init(name: "user_id", value: "eq.\(key)")]))
        read.setValue(SupabaseAuth.anonKey, forHTTPHeaderField: "apikey")
        read.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let (data, _) = try? await URLSession.shared.data(for: read),
           let rows = try? JSONDecoder().decode([Row].self, from: data),
           let existing = rows.first?.display_name, !existing.isEmpty {
            return existing
        }

        // Upsert: the row may not exist yet for a brand-new account.
        var write = URLRequest(url: SupabaseAuth.baseURL.appending(path: "rest/v1/profiles")
            .appending(queryItems: [.init(name: "on_conflict", value: "user_id")]))
        write.httpMethod = "POST"
        write.setValue(SupabaseAuth.anonKey, forHTTPHeaderField: "apikey")
        write.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        write.setValue("application/json", forHTTPHeaderField: "Content-Type")
        write.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        write.httpBody = try? JSONSerialization.data(withJSONObject: ["user_id": key, "display_name": name])
        guard let (_, response) = try? await URLSession.shared.data(for: write),
              (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
        namesByUser[key] = name
        (UserDefaults(suiteName: SharedInbox.groupID) ?? .standard).set(namesByUser, forKey: Self.profilesCacheKey)
        return name
    }

    /// Writes the signed-in user's display name, overwriting whatever is
    /// there. Onboarding uses this so a typed name wins over Apple's
    /// one-time suggestion; `claimDisplayName` stays fill-only.
    /// Returns nil on success, otherwise a message for the person.
    func setDisplayName(_ proposed: String) async -> String? {
        let offline = "Couldn\u{2019}t save your name. Check the connection and try again."
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines).cappedScalars(24)
        guard !name.isEmpty else { return "Type a name first." }
        guard let uid = SupabaseAuth.shared.userId,
              let token = try? await SupabaseAuth.shared.validToken() else { return offline }
        let key = uid.uuidString.lowercased()
        var write = URLRequest(url: SupabaseAuth.baseURL.appending(path: "rest/v1/profiles")
            .appending(queryItems: [.init(name: "on_conflict", value: "user_id")]))
        write.httpMethod = "POST"
        write.setValue(SupabaseAuth.anonKey, forHTTPHeaderField: "apikey")
        write.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        write.setValue("application/json", forHTTPHeaderField: "Content-Type")
        write.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        write.timeoutInterval = 15
        write.httpBody = try? JSONSerialization.data(withJSONObject: ["user_id": key, "display_name": name])
        guard let (_, response) = try? await URLSession.shared.data(for: write),
              (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return offline }
        namesByUser[key] = name
        (UserDefaults(suiteName: SharedInbox.groupID) ?? .standard).set(namesByUser, forKey: Self.profilesCacheKey)
        return nil
    }

    /// RLS scopes the table to the caller's group; a failure just leaves
    /// the cached (or derived) names in place.
    private func fetch<T: Decodable>(table: String, select: String) async -> [T]? {
        do {
            let jwt = try await SupabaseAuth.shared.validToken()
            var request = URLRequest(
                url: SupabaseAuth.baseURL
                    .appending(path: "rest/v1/\(table)")
                    .appending(queryItems: [.init(name: "select", value: select)])
            )
            request.setValue(SupabaseAuth.anonKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try JSONDecoder().decode([T].self, from: data)
        } catch {
            return nil
        }
    }
}

extension String {
    /// At most `limit` unicode scalars — the unit Postgres's `char_length`
    /// counts — without ever splitting a character (a flag or a family
    /// emoji is several scalars but one character; it stays or goes whole).
    func cappedScalars(_ limit: Int) -> String {
        var out = ""
        var used = 0
        for ch in self {
            let n = ch.unicodeScalars.count
            if used + n > limit { break }
            out.append(ch)
            used += n
        }
        return out
    }
}
