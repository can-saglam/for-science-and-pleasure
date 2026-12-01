import CoreLocation
import EventKit
import SwiftData

// Actions shared by the detail sheet, swipe actions, and context menus.
extension Item {
    var isTrashed: Bool { deletedAt != nil }

    /// Who saved or last edited this, for sync salvage and "Added by".
    func stampAuthor() {
        let me = SupabaseAuth.shared.userId
        if createdBy == nil { createdBy = me }
        updatedBy = me
    }

    func softDelete() {
        deletedAt = .now
        updatedAt = .now
        stampAuthor()
        modelContext?.saveOrReport()
        let id = self.id
        Task { @MainActor in SupabaseSync.setDeleted(id, true) }
    }

    /// The day We Did Go records: a plan's day once it's come, else today,
    /// unless the event is already over, when it can only have been gone
    /// to by its last day.
    var defaultWentOn: String {
        let today = DayString.today()
        if let planOn, planOn <= today { return planOn }
        guard isEvent, timeBucket == .past, let last = endsOn ?? startsOn, last <= today else { return today }
        return last
    }

    func markDone() {
        status = Item.Status.done
        wentOn = defaultWentOn
        clearReminder()
        updatedAt = .now
        stampAuthor()
        modelContext?.saveOrReport()
    }

    /// Back from We Did Go to the active library. A plan it went with is
    /// history now, not a question for tomorrow morning.
    func putBack() {
        status = Item.Status.saved
        wentOn = nil
        keep = nil
        visitsJSON = nil
        if let planOn, planOn < DayString.today() { clearPlan() }
        updatedAt = .now
        stampAuthor()
        modelContext?.saveOrReport()
    }

    /// Again? — yes. The visit that got it here starts the log.
    func keepInRotation() {
        keep = Item.Keep.rotation
        if visits.isEmpty {
            visits = [Visit(on: wentOn ?? defaultWentOn, by: SupabaseAuth.shared.userId)]
        }
        touchAndSave()
    }

    /// Again? — no.
    func onceWasEnough() {
        keep = Item.Keep.once
        touchAndSave()
    }

    /// Off the shelf, back to an ordinary place you've been. Its visits stay.
    func takeOutOfRotation() {
        keep = nil
        touchAndSave()
    }

    /// Another visit to a place in rotation: today goes on top of the log.
    func wentAgain() {
        let today = DayString.today()
        var log = visitLog
        if log.first?.on != today {
            log.insert(Visit(on: today, by: SupabaseAuth.shared.userId), at: 0)
        }
        visits = log
        wentOn = today
        status = Item.Status.done
        if let planOn, planOn <= today { clearPlan() }
        touchAndSave()
    }

    private func touchAndSave() {
        updatedAt = .now
        stampAuthor()
        modelContext?.saveOrReport()
    }

    var coordinate: CLLocationCoordinate2D? {
        guard let lat, let lng else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    /// "Venue, Area, London" — what a maps app should search for. Nil when
    /// the save names no place (an event with only a title).
    var placeQuery: String? {
        guard let place = venue ?? (kind == Item.Kind.place ? title : nil) else { return nil }
        let city = HomeStore.cached()?.locality
        return ([place, area, city].compactMap(\.self)).joined(separator: ", ")
    }

    /// Wherever the user chose to get directions (Settings → Directions).
    var directionsURL: URL? { TransportApp.current.url(for: self) }

    /// Google Maps link, built on the fly — the app opens it directly if
    /// installed, the web version otherwise. A named search gets the full
    /// place card (hours, photos); coordinates are the fallback pin.
    var googleMapsURL: URL? {
        let query: String
        if let placeQuery {
            query = placeQuery
        } else if let coordinate {
            query = "\(coordinate.latitude),\(coordinate.longitude)"
        } else {
            return nil
        }
        var components = URLComponents(string: "https://www.google.com/maps/search/")!
        components.queryItems = [
            .init(name: "api", value: "1"),
            .init(name: "query", value: query),
        ]
        return components.url
    }

    /// What a share sends: the page it came from, or a map anyone can open
    /// (never the sender's own directions app). The trackers links carry,
    /// some of which name whoever first shared them, are left behind.
    var shareURL: URL? {
        sharesPage ? url.flatMap(URL.init(string:)).map(Self.untracked) : googleMapsURL
    }

    /// The share link is the save's own page, not a map put in its place.
    var sharesPage: Bool {
        url.flatMap(URL.init(string:)).map { $0.scheme == "https" || $0.scheme == "http" } ?? false
    }

    /// Text alongside a shared link, enough to make sense in a chat.
    var shareMessage: String {
        var lines = [title]
        let place = [venue, area].compactMap(\.self).joined(separator: ", ")
        if !place.isEmpty { lines.append(place) }
        if let dateLine { lines.append(dateLine) }
        return lines.joined(separator: "\n")
    }

    private static let trackers: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igsh", "igshid", "stkn", "si", "ref_src",
    ]

    static func untracked(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = parts.queryItems, !items.isEmpty
        else { return url }
        let kept = items.filter { item in
            let name = item.name.lowercased()
            return !name.hasPrefix("utm_") && !trackers.contains(name)
        }
        guard kept.count != items.count else { return url }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    /// The plan, when there is one: its time for a couple of hours, or its
    /// day. Otherwise an all-day event spanning the item's window.
    func addToCalendar() async throws {
        let plan = upcomingPlan
        guard let start = (plan ?? startsOn).flatMap(DayString.date) else { return }
        let store = EKEventStore()
        guard try await store.requestWriteOnlyAccessToEvents() else {
            throw NSError(
                domain: "CanWeGo", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Calendar access was declined."]
            )
        }
        let event = EKEvent(eventStore: store)
        event.title = title
        if plan != nil, let at = planInstant {
            event.timeZone = DayString.timeZone
            event.startDate = at
            event.endDate = at.addingTimeInterval(Item.planCalendarHours * 3600)
        } else {
            event.isAllDay = true
            event.startDate = start
            event.endDate = plan == nil ? endsOn.flatMap(DayString.date) ?? start : start
        }
        event.location = [venue, area].compactMap(\.self).joined(separator: ", ")
        event.notes = [summary, url].compactMap(\.self).joined(separator: "\n\n")
        event.calendar = CalendarChoice.calendar(in: store) ?? store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
        Self.calendarLog[id.uuidString] = calendarKey
    }

    /// This phone already put it in the calendar for these dates. Write-only
    /// access can't look there, so it's remembered instead; a new plan day
    /// or time reads as not added.
    var isInCalendar: Bool { Self.calendarLog[id.uuidString] == calendarKey }

    /// The same, for a plan not saved yet.
    func isInCalendar(day: String, time: String?) -> Bool {
        Self.calendarLog[id.uuidString] == [day, time ?? ""].joined(separator: "|")
    }

    private var calendarKey: String {
        let plan = upcomingPlan
        return [plan ?? startsOn, plan == nil ? endsOn : planTime].map { $0 ?? "" }.joined(separator: "|")
    }

    private static var calendarLog: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "calendarAdded") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "calendarAdded") }
    }
}
