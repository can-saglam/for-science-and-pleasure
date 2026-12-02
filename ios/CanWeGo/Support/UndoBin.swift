import Foundation
import UIKit
import SwiftData

/// A plain copy of an item's fields, so a swipe-delete can be taken back
/// after the model object itself is gone.
struct ItemSnapshot {
    var id: UUID
    var kind: String
    var title: String
    var summary: String?
    var venue: String?
    var area: String?
    var address: String?
    var url: String?
    var imageUrl: String?
    var startsOn: String?
    var endsOn: String?
    var reminderOffsetDays: Int?
    var reminderAnchor: String?
    var remindAt: String?
    var remindTime: String?
    var planOn: String?
    var planTime: String?
    var plannedBy: UUID?
    var wentOn: String?
    var keep: String?
    var keptOn: String?
    var price: String?
    var category: String?
    var notes: String?
    var status: String
    var colorHex: String?
    var lat: Double?
    var lng: Double?
    var placeId: String?
    var showingsJSON: String?
    var addedByEmail: String?
    var source: String?
    var groupId: UUID?
    var createdBy: UUID?
    var sortOrder: Double?
    var createdAt: Date
    var updatedAt: Date
}

extension Item {
    var snapshot: ItemSnapshot {
        ItemSnapshot(
            id: id, kind: kind, title: title, summary: summary, venue: venue,
            area: area, address: address, url: url, imageUrl: imageUrl,
            startsOn: startsOn, endsOn: endsOn,
            reminderOffsetDays: reminderOffsetDays, reminderAnchor: reminderAnchor,
            remindAt: remindAt, remindTime: remindTime,
            planOn: planOn, planTime: planTime, plannedBy: plannedBy, wentOn: wentOn,
            keep: keep, keptOn: keptOn, price: price,
            category: category, notes: notes, status: status,
            colorHex: colorHex, lat: lat, lng: lng, placeId: placeId, showingsJSON: showingsJSON,
            addedByEmail: addedByEmail, source: source, groupId: groupId, createdBy: createdBy,
            sortOrder: sortOrder, createdAt: createdAt, updatedAt: updatedAt
        )
    }

    convenience init(restoring s: ItemSnapshot) {
        self.init()
        id = s.id
        kind = s.kind
        title = s.title
        summary = s.summary
        venue = s.venue
        area = s.area
        address = s.address
        url = s.url
        imageUrl = s.imageUrl
        startsOn = s.startsOn
        endsOn = s.endsOn
        reminderOffsetDays = s.reminderOffsetDays
        reminderAnchor = s.reminderAnchor
        remindAt = s.remindAt
        remindTime = s.remindTime
        planOn = s.planOn
        planTime = s.planTime
        plannedBy = s.plannedBy
        keep = s.keep
        keptOn = s.keptOn
        wentOn = s.wentOn
        price = s.price
        category = s.category
        notes = s.notes
        status = s.status
        colorHex = s.colorHex
        lat = s.lat
        lng = s.lng
        placeId = s.placeId
        showingsJSON = s.showingsJSON
        addedByEmail = s.addedByEmail
        source = s.source
        groupId = s.groupId
        createdBy = s.createdBy
        sortOrder = s.sortOrder
        createdAt = s.createdAt
        updatedAt = s.updatedAt
    }
}

/// Holds the most recent deletion — and the most recent "We did go!" —
/// for a few seconds so the toasts in ContentView can offer an Undo.
@Observable
final class UndoBin {
    static let shared = UndoBin()

    /// How long every Undo stays on offer. The toast's ring drains over it.
    /// With VoiceOver it waits long enough to be found and read.
    @MainActor static var window: Double { UIAccessibility.isVoiceOverRunning ? 20 : 8 }

    private(set) var deleted: ItemSnapshot?
    private var expiry: Task<Void, Never>?

    /// The item just marked done. Unlike a delete it still exists, so the
    /// id is enough to take it back.
    /// `shelf` is where it stood before, so Undo puts it back there and
    /// not on the shelf the undo bar's Keep just put it on.
    private(set) var done: (id: UUID, title: String, askAgain: Bool, shelf: (keep: String?, on: String?))?

    /// A place just marked done from its page: the Again? sheet asks
    /// about it once the page has gone.
    var asking: UUID?
    private var doneExpiry: Task<Void, Never>?

    /// The item just saved from the capture sheet. Undo here is a delete,
    /// which in turn lands in `deleted` — so a slip can be un-undone too.
    private(set) var saved: (id: UUID, title: String)?
    private var savedExpiry: Task<Void, Never>?

    /// A plan just removed: the day, time and who made it, so Undo can put
    /// it back for everyone.
    private(set) var unplanned: (id: UUID, title: String, day: String, time: String?, by: UUID?)?
    private var unplannedExpiry: Task<Void, Never>?

    /// The card that just arrived in the library — a save from the sheet
    /// or the share extension, a delete taken back, a done put back. The
    /// list scrolls to it and it lifts for a moment, so the eye
    /// finds where it went instead of reading a toast about it.
    private(set) var landed: UUID?
    private var landedExpiry: Task<Void, Never>?

    func land(_ id: UUID) {
        landed = id
        landedExpiry?.cancel()
        landedExpiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            if self.landed == id { self.landed = nil }
        }
    }

    func stash(_ snapshot: ItemSnapshot) {
        deleted = snapshot
        expiry?.cancel()
        expiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled else { return }
            self.deleted = nil
        }
    }

    @MainActor
    func stashUnplanned(_ item: Item) {
        guard let day = item.planOn else { return }
        unplanned = (item.id, item.title, day, item.planTime, item.plannedBy)
        unplannedExpiry?.cancel()
        unplannedExpiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled else { return }
            self.unplanned = nil
        }
    }

    @MainActor
    func undoUnplan(in context: ModelContext) {
        guard let unplanned, let item = Self.fetch(unplanned.id, in: context) else { return }
        item.planOn = unplanned.day
        item.planTime = unplanned.time
        item.plannedBy = unplanned.by
        item.updatedAt = .now
        context.saveOrReport()
        land(item.id)
        unplannedExpiry?.cancel()
        self.unplanned = nil
    }

    func stashDone(_ item: Item) {
        done = (item.id, item.title, item.isPlace && item.keep == nil, (item.keep, item.keptOn))
        doneExpiry?.cancel()
        doneExpiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled else { return }
            self.done = nil
        }
    }

    func stashSaved(_ item: Item) {
        saved = (item.id, item.title)
        land(item.id)
        savedExpiry?.cancel()
        savedExpiry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled else { return }
            self.saved = nil
        }
    }

    @MainActor
    func undoSave(in context: ModelContext) {
        guard let saved else { return }
        let id = saved.id
        if let item = Self.fetch(id, in: context) {
            finishUndoSave(item)
            return
        }
        // A save that just landed can miss the first fetch. Leave the
        // toast up and try once more, so Undo doesn't vanish as a no-op.
        Task { @MainActor in
            guard self.saved?.id == id else { return }
            if let item = Self.fetch(id, in: context) {
                finishUndoSave(item)
            }
        }
    }

    @MainActor
    private func finishUndoSave(_ item: Item) {
        stash(item.snapshot)
        item.softDelete()
        savedExpiry?.cancel()
        saved = nil
    }

    private static func fetch(_ id: UUID, in context: ModelContext) -> Item? {
        let fetch = FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(fetch).first
    }

    /// The undo bar's Keep: a swipe has no room for the whole question,
    /// so one tap keeps it. Undo still takes the whole visit back.
    func keepDone(in context: ModelContext) {
        guard let done, let item = Self.fetch(done.id, in: context) else { return }
        item.keepInRotation()
        self.done = (done.id, done.title, false, done.shelf)
    }

    func undoDone(in context: ModelContext) {
        guard let done else { return }
        let id = done.id
        guard let item = Self.fetch(id, in: context) else { return }
        item.keep = done.shelf.keep
        item.keptOn = done.shelf.on
        item.putBack()
        land(item.id)
        doneExpiry?.cancel()
        self.done = nil
    }

    func restore(into context: ModelContext) {
        guard let deleted else { return }
        let id = deleted.id
        let fetch = FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })
        if let item = try? context.fetch(fetch).first {
            item.deletedAt = nil
            item.updatedAt = .now
            item.stampAuthor()
            context.saveOrReport()
            Task { @MainActor in SupabaseSync.setDeleted(item.id, false) }
            clear()
            land(item.id)
            return
        }
        let item = Item(restoring: deleted)
        // Fresh timestamp so the resurrected item wins over the remote
        // soft delete instead of being re-deleted on the next pull.
        item.updatedAt = .now
        item.stampAuthor()
        context.insert(item)
        context.saveOrReport()
        Task { @MainActor in SupabaseSync.setDeleted(item.id, false) }
        clear()
        land(item.id)
    }

    func clear() {
        expiry?.cancel()
        deleted = nil
    }

    /// Every pending Undo at once — the library it referred to is gone.
    func clearAll() {
        clear()
        doneExpiry?.cancel(); done = nil
        savedExpiry?.cancel(); saved = nil
        landedExpiry?.cancel(); landed = nil
    }
}
