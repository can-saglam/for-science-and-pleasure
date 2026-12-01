import CoreSpotlight
import SwiftData
import SwiftUI
import UIKit

/// Where the bottom bar's add button actually sits, in global coordinates —
/// the map's locate-me control docks itself directly above it.
@Observable
final class PlusButtonFrame {
    static let shared = PlusButtonFrame()
    /// Read off the tab bar's own Add button.
    var measured: CGRect = .zero
    /// A ghost laid out with the bar's known metrics, in case the read
    /// ever comes back empty.
    var fallback: CGRect = .zero
    var screen: CGRect = .zero
    /// A reading from before a turn or a fold can sit off the new screen.
    var best: CGRect {
        let onScreen = measured != .zero && (screen == .zero || screen.contains(CGPoint(x: measured.midX, y: measured.midY)))
        return onScreen ? measured : fallback
    }

    /// The Add circle when the bars run down the side (iPhone Duo). A
    /// reading left over from the bottom bar, or from before a fold or a
    /// turn, gives way to the side bar's known metrics.
    var side: CGRect {
        let fresh = measured.height > 0 && measured.height < 56 && abs(screen.maxY - measured.maxY) < 40
        return fresh ? measured : Self.sideGhost(in: screen)
    }

    /// The side bar's Add circle by its metrics: 48 pt, 24 pt in from the
    /// trailing edge and the bottom of the screen.
    static func sideGhost(in screen: CGRect) -> CGRect {
        let side: CGFloat = 48, inset: CGFloat = 24
        return CGRect(x: screen.maxX - inset - side, y: screen.maxY - inset - side, width: side, height: side)
    }

    /// The bar's Add circle by its known metrics: 62 pt, 21 pt in from the
    /// trailing edge and the bottom of the screen.
    static func ghost(in screen: CGRect) -> CGRect {
        let side: CGFloat = 62, inset: CGFloat = 21
        return CGRect(x: screen.maxX - inset - side, y: screen.maxY - inset - side, width: side, height: side)
    }
}

/// Reports the on-screen frame of the tab bar's Add circle. UIKit draws
/// that button and never publishes where, so this reads it back through
/// public API: the bar's subview tree and the button's accessibility label
/// (which is the tab's title).
private struct TabBarAddButtonReader: UIViewRepresentable {
    let title: String
    /// Anything that changes with the screen. Unfolding iPhone Duo or
    /// turning it moves the bar without laying this view out again, so a
    /// new screen reads again.
    let screen: CGRect

    func makeUIView(context: Context) -> ReaderView { ReaderView(title: title) }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.scheduleRead()
        if view.screen != screen {
            view.screen = screen
            view.readAfterBarSettles()
        }
    }

    final class ReaderView: UIView {
        private let title: String
        var screen: CGRect = .zero

        init(title: String) {
            self.title = title
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("unused") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            scheduleRead()
            // The bar settles a beat after the content on first launch.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.read() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scheduleRead()
        }

        private var readPending = false

        func scheduleRead() {
            // The bar lays out after us; read once this pass has settled.
            // One read per pass, however many updates asked: each walks
            // the whole window.
            guard !readPending else { return }
            readPending = true
            DispatchQueue.main.async { [weak self] in
                self?.readPending = false
                self?.read()
            }
        }

        /// The bar animates to its new place; a read straight away can
        /// catch it on the way.
        func readAfterBarSettles() {
            for delay in [0.4, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.read() }
            }
        }

        /// Add only sits in the bar as a tab so it can be the system's
        /// glass circle; it's an action, so VoiceOver should hear a button
        /// that opens the composer, not a search tab. The bar's own button
        /// for it is the one round control in the bar. Set on every read:
        /// the bar can rebuild its buttons.
        private func presentAddAsButton() {
            guard let add = window?.firstDescendant(where: { $0 is UITabBar })?
                .firstDescendant(where: {
                    $0.isAccessibilityElement && (40...90).contains($0.bounds.width)
                        && abs($0.bounds.width - $0.bounds.height) < 8
                })
            else { return }
            if add.accessibilityTraits != .button { add.accessibilityTraits = .button }
            if add.accessibilityLabel != title { add.accessibilityLabel = title }
            if add.accessibilityHint == nil { add.accessibilityHint = "Opens the composer" }
        }

        private func read() {
            presentAddAsButton()
            // iPhone Duo's bar down the side isn't a UITabBar, so failing
            // that, any button-sized view carrying the tab's title.
            guard let window,
                  let add = window.firstDescendant(where: { $0 is UITabBar })?
                      .firstDescendant(where: { $0.accessibilityLabel == title && $0.bounds.width >= 40 })
                    ?? window.firstDescendant(where: {
                        $0.accessibilityLabel == title && (40...90).contains($0.bounds.width)
                            && abs($0.bounds.width - $0.bounds.height) < 8
                    })
            else { return }
            let rect = add.convert(add.bounds, to: nil)
            guard rect.width > 0, rect != PlusButtonFrame.shared.measured else { return }
            PlusButtonFrame.shared.measured = rect
        }
    }
}

private extension UIView {
    func firstDescendant(where test: (UIView) -> Bool) -> UIView? {
        for sub in subviews {
            if test(sub) { return sub }
            if let hit = sub.firstDescendant(where: test) { return hit }
        }
        return nil
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var items: [Item]
    // CWG_CAPTURE is only set by automated screenshot runs.
    @State private var captureOpen = ProcessInfo.processInfo.environment["CWG_CAPTURE"] != nil
    // CWG_TAB is only set by automated screenshot runs; users always start at 0.
    @State private var tab = ProcessInfo.processInfo.environment["CWG_TAB"].flatMap(Int.init) ?? 0
    @State private var undoBin = UndoBin.shared
    @State private var syncStatus = SyncStatus.shared
    @State private var group = GroupStore.shared
    /// A share-sheet or Siri save is waiting on a full day or a full
    /// category. CWG_PAYWALL (screenshot runs) opens it straight away:
    /// `browse`, `seats`, `daily`, or a category.
    @State private var inboxAsk: ParkedAsk? = ProcessInfo.processInfo.environment["CWG_PAYWALL"].map {
        let reason: PlusReason = switch $0 {
        case "browse": .browsing
        case "seats": .seats
        case "daily": .daily
        default: .category($0)
        }
        return ParkedAsk(id: "screenshot", reason: reason, item: nil)
    }
    /// An item summoned from outside the lists: a tapped reminder
    /// notification or a Spotlight result.
    @State private var deepLinked: Item?
    /// A notification/widget/Spotlight tap on a save that no longer exists.
    @State private var goneItem = false
    /// A save link that couldn't be opened: why, and the token to retry.
    @State private var sharedFailure: SharedFailure?
    /// An invite code that arrived by link; presents the Join sheet.
    @State private var joinCode: String?
    /// A passing word from elsewhere in the app (`.cwgBanner`), shown with
    /// the undo toasts for a few seconds.
    @State private var banner: String?
    /// Plans whose day has gone by: "Did you make it?"
    @State private var followUp: PlanFollowUp?
    @State private var finishedPass: FinishedPass?
    /// The Events tab wears today's date; refreshed when the app comes
    /// forward so an overnight leave doesn't leave yesterday on the bar.
    @State private var dayOfMonth = Calendar.current.component(.day, from: Date())

    /// Reads the Add circle off the tab bar, and keeps the by-the-metrics
    /// fallback in step with the screen: this view's frame plus its safe
    /// area insets is the full screen, so `maxY` is the screen bottom.
    private var plusButtonProbe: some View {
        Color.clear
            .onGeometryChange(for: CGRect.self) { proxy in
                let frame = proxy.frame(in: .global)
                let safe = proxy.safeAreaInsets
                return CGRect(
                    x: frame.minX - safe.leading,
                    y: frame.minY - safe.top,
                    width: frame.width + safe.leading + safe.trailing,
                    height: frame.height + safe.top + safe.bottom
                )
            } action: { screen in
                PlusButtonFrame.shared.screen = screen
                PlusButtonFrame.shared.fallback = PlusButtonFrame.ghost(in: screen)
            }
            .background {
                TabBarAddButtonReader(title: Self.addTitle, screen: PlusButtonFrame.shared.fallback)
                    .frame(width: 0, height: 0)
            }
            .allowsHitTesting(false)
    }

    private var tabs: some View {
        // The system tab bar is the only place the bubbly light-bend
        // lives — a custom glass pill can slide, it cannot refract.
        // Add is a search-role tab so it renders as the trailing glass
        // circle; selecting it opens capture and lands back on the tab
        // you were on (see `addAwareTab`).
        TabView(selection: addAwareTab) {
            Tab("Events", systemImage: eventsGlyph, value: 0) {
                LibraryView(kind: Item.Kind.event)
            }
            Tab("Places", systemImage: "building.columns", value: 1) {
                LibraryView(kind: Item.Kind.place)
            }
            Tab(Self.addTitle, systemImage: "plus", value: 2, role: .search) {
                // Never reaches the screen: the selection is handed back
                // in the same update, before UIKit installs this page.
                Color.clear
            }
        }
        // iOS 27 folds the search tab into the bar as a third item unless
        // the bar is told selecting it is how search starts.
        .tabViewSearchActivation(.searchTabSelection)
        // Step 2 of the Add tap: the state really did change to 2, so
        // SwiftUI now pushes the old tab back to the tab bar controller.
        .onChange(of: tab) { old, new in
            if new == addTab { tab = old }
        }
        .sensoryFeedback(.selection, trigger: tab) { (old: Int, new: Int) -> Bool in
            old != addTab && new != addTab
        }
        // Locate-me docks above Add. The system circle's frame is read
        // straight off the tab bar; the fallback is the same circle placed
        // by the bar's metrics — 62 pt, 21 pt in from the trailing edge and
        // the screen bottom — off this full-screen view's own frame, so it
        // lands exactly where the read would.
        .background { plusButtonProbe }
        .sheet(isPresented: $captureOpen) {
            CaptureView(manualKind: tab == 1 ? Item.Kind.place : Item.Kind.event)
        }
        .sheet(item: $inboxAsk) { ask in
            if ask.reason == .daily, group.card?.isPlus == true {
                BusyDaySheet(incoming: ask.item)
            } else {
                PlusPaywall(
                    reason: ask.reason, incoming: ask.item,
                    onUnlocked: { drainInbox() }
                )
            }
        }
        // The kill switch. Server-driven; CWG_FORCE_UPDATE only exists so
        // automated runs can photograph the screen without touching the
        // real min_build.
        .fullScreenCover(isPresented: Binding(
            get: { syncStatus.updateRequired || ProcessInfo.processInfo.environment["CWG_FORCE_UPDATE"] != nil },
            set: { _ in }
        )) {
            UpdateRequiredView()
        }
        .sheet(item: $deepLinked) { ItemDetailView(item: $0) }
        .alert("This save was removed", isPresented: $goneItem) {
            Button("OK") {}
        } message: {
            Text("One of you deleted it since, so there\u{2019}s nothing left to open. Everything else is where you left it.")
        }
        // The card says this account is in a different group from the one
        // the local library was pulled for (someone joined or left from
        // another device). The sync engine owns the swap; just run it.
        .onChange(of: group.libraryIsForeign) { _, foreign in
            if foreign { Task { await SupabaseSync.sync(context: context) } }
        }
        // …and it says so, once, after the new library has landed.
        .alert(
            "Now showing \u{201c}\(syncStatus.librarySwappedTo ?? "your list")\u{201d}",
            isPresented: Binding(
                get: { syncStatus.librarySwappedTo != nil },
                set: { if !$0 { syncStatus.librarySwappedTo = nil } }
            )
        ) {
            Button("OK") {}
        } message: {
            Text("Your saves now come from this list. See who\u{2019}s on it in Settings.")
        }
        // The library is about to be replaced — close anything showing an item.
        .onReceive(NotificationCenter.default.publisher(for: .cwgLibraryWillSwap)) { _ in
            deepLinked = nil
            followUp = nil
            finishedPass = nil
        }
        // A last-chance notification tapped while the app is alive.
        .onReceive(NotificationCenter.default.publisher(for: .cwgOpenItem)) { note in
            if let id = note.object as? UUID { openItem(id) }
        }
        // A link saved through Siri while the app is on screen: land it now
        // rather than on the next foreground.
        .onReceive(NotificationCenter.default.publisher(for: .cwgInboxChanged)) { _ in
            if scenePhase == .active { drainInbox() }
        }
        // Visual Intelligence: a picture to save, or a search to show.
        .onReceive(Self.visualHandoffs) { _ in
            takeVisualHandoff()
        }
        // A save tapped in iOS system search.
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
               let id = UUID(uuidString: raw) {
                openItem(id)
            }
        }
        // The home-screen widget deep-links canwego://item/<uuid>, and
        // canwego://add from its empty state.
        .onOpenURL { openOwnLink($0) }
        // An invite link while signed in: straight to the Join sheet with
        // the code filled in (RootGate parks it; a cold start reads it
        // from there once this view exists).
        .onReceive(NotificationCenter.default.publisher(for: .cwgJoinCode)) { note in
            if let code = note.object as? String { joinCode = code }
        }
        // A save link: its card opens in the composer, ready to save.
        .onReceive(NotificationCenter.default.publisher(for: .cwgSharedSave)) { note in
            if let token = note.object as? String { openShared(token) }
        }
        .task {
            if let token = ShareGate.pendingToken { openShared(token) }
            if let code = JoinGate.pendingCode { joinCode = code }
            await readVisualProbe()
        }
        .sheet(isPresented: Binding(
            get: { joinCode != nil },
            set: { if !$0 { joinCode = nil; JoinGate.pendingCode = nil } }
        )) {
            JoinSheet(initialCode: joinCode)
        }
    }

    /// The tabs plus their sheets and deep-link plumbing (`tabs`), then
    /// the overlays and lifecycle. Two chains: one was more than the
    /// type-checker would finish in reasonable time.
    var body: some View {
        tabs
        // Five-second Undo after a save, a swipe-delete or "We did go!".
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let banner {
                    Text(banner)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .glassEffect(.regular, in: .capsule)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
                if let saved = undoBin.saved {
                    undoToast("Saved \u{201c}\(saved.title)\u{201d}") {
                        undoBin.undoSave(in: context)
                    }
                }
                if let deleted = undoBin.deleted {
                    undoToast("Deleted \u{201c}\(deleted.title)\u{201d}") {
                        undoBin.restore(into: context)
                    }
                }
                if let done = undoBin.done {
                    undoToast(Voice.didGoTo(done.title), again: done.askAgain && items.first(where: { $0.id == done.id })?.keep == nil ? {
                        undoBin.keepDone(in: context)
                    } : nil) {
                        undoBin.undoDone(in: context)
                    }
                }
                if undoBin.unplanned != nil {
                    undoToast("Plan removed") {
                        undoBin.undoUnplan(in: context)
                    }
                }            }
            .padding(.horizontal, 24)
            .padding(.bottom, 72)
            .accessibilityElement(children: .contain)
            // Scoped to the toasts: on the whole tree these animated
            // whatever else changed in the same update, list rows included.
            .animation(reduceMotion ? nil : .snappy, value: undoBin.saved?.id)
            .animation(reduceMotion ? nil : .snappy, value: undoBin.deleted?.id)
            .animation(reduceMotion ? nil : .snappy, value: undoBin.done?.id)
            .animation(reduceMotion ? nil : .snappy, value: undoBin.unplanned?.id)
            .animation(reduceMotion ? nil : .snappy, value: banner)
        }
        // Here, not on the toasts' stack: with nothing showing, that stack
        // is empty and never subscribes.
        .onReceive(NotificationCenter.default.publisher(for: .cwgBanner)) { note in
            guard let message = note.object as? String else { return }
            showBanner(message)
        }
        .onChange(of: undoBin.saved?.id) { _, id in
            if id != nil { announceUndo("Saved. Undo available.") }
        }
        // A card landing on the other tab: go there, so the lift is seen.
        .onChange(of: undoBin.landed) { _, id in followLanding(id) }
        .onChange(of: undoBin.deleted?.id) { _, id in
            if id != nil { announceUndo("Deleted. Undo available.") }
        }
        .onChange(of: undoBin.done?.id) { _, id in
            if id != nil { announceUndo("\(Voice.didGo). Undo available.") }
        }
        .onChange(of: undoBin.unplanned?.id) { _, id in
            if id != nil { announceUndo("Plan removed. Undo available.") }
        }
        // First sign-in on a fresh install: don't present empty tabs while
        // the shared library is still on its way down — and if that first
        // pull fails, say so instead of leaving a silent blank app. The same
        // curtain covers a store that belongs to another account until the
        // sync engine has replaced it.
        .overlay {
            ZStack { firstPullCurtain }
                // Only the curtain eases. On the whole tree this animated
                // everything a sync start or finish landed with: pulled
                // rows, and thumbnails arriving in cards.
                .animation(.snappy, value: syncStatus.syncing)
        }
        // Controls pick up the theme's accent; the selected tab, toolbar
        // buttons, and links all shift with it.
        .tint(AppBackground.accent)
        .appColorScheme()
        .task {
            // Bundle seeds are only for the offline demo path (CWG_SKIP_AUTH);
            // signed-in libraries come from the first Supabase pull instead.
            if !SupabaseAuth.shared.signedIn {
                SeedImporter.runIfNeeded(context: context)
            }
            // One "opened" per launch; the share tip waits for the second.
            await ShareTip.appOpened.donate()
        }
        // Sweep anything the share extension parked in the App Group inbox,
        // then refresh the shared URL index.
        .onChange(of: scenePhase, initial: true) { _, phase in
            // On a stand-in store nothing is mirrored out: it's empty.
            guard !StandInStore.active else { return }
            if phase == .active { becameActive() }
            if phase == .background { WidgetStore.syncLock(items: items.filter { !$0.isTrashed }) }
        }
        // Any local save (add, edit, done, delete-undo…) syncs to the shared
        // table after a short debounce.
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            guard !StandInStore.active else { return }
            SupabaseSync.saved(context: context)
            #if !APP_EXTENSION
            Task { await SecondSaveNudge.refresh(items: items) }
            #endif
        }
        // Gone and unreachable are different problems: only one is fixed
        // by trying again.
        .alert(
            sharedFailure?.title ?? "",
            isPresented: Binding(get: { sharedFailure != nil }, set: { if !$0 { sharedFailure = nil } }),
            presenting: sharedFailure
        ) { failure in
            if failure.reason == .missing {
                Button("OK") {}
            } else {
                Button("Not now", role: .cancel) {}
                Button("Retry") { openShared(failure.token) }
            }
        } message: { failure in
            Text(failure.message)
        }
        .sheet(item: $followUp) { PlanFollowUpSheet(items: $0.items) }
        .sheet(item: againItem) { AgainSheet(item: $0) }
        .sheet(item: $finishedPass) { FinishedPassSheet(items: $0.items) }
    }

    /// The morning after a plan, once the pull has brought everyone's
    /// answers in: only onto the plain list, never over another sheet or a
    /// save that was opened from outside. With no plan to ask about, the
    /// week's pass over finished events gets the same chance.
    private func offerFollowUp() {
        #if !APP_EXTENSION
        guard followUp == nil, finishedPass == nil, deepLinked == nil, !captureOpen, joinCode == nil, inboxAsk == nil,
              syncStatus.hasSyncedOnce, !syncStatus.updateRequired, !group.libraryIsForeign,
              scenePhase == .active
        else { return }
        let presenting = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }
            .first
        guard presenting == nil else { return }
        let over = items.filter(\.planIsOver).sorted { ($0.planOn ?? "") < ($1.planOn ?? "") }
        // Put off today ("later"): not again until tomorrow, however
        // often the list syncs meanwhile.
        if !over.isEmpty {
            guard PlanFollowUp.due else { return }
            followUp = PlanFollowUp(items: over)
            return
        }
        guard FinishedPass.due else { return }
        let finished = FinishedPass.candidates(items)
        guard !finished.isEmpty else { return }
        FinishedPass.offered()
        finishedPass = FinishedPass(items: finished)
        #endif
    }

    @ViewBuilder
    private var firstPullCurtain: some View {
        if SupabaseAuth.shared.signedIn, !syncStatus.hasSyncedOnce,
           items.isEmpty || group.libraryIsForeign {
            if syncStatus.syncing {
                VStack(spacing: 16) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(AppBackground.ink)
                    Text("Pulling your shared list…")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { ThemeFill(color: AppBackground.base) }
                .transition(.opacity)
            } else if let problem = syncStatus.problem {
                VStack(spacing: 14) {
                    Image(systemName: problem.status == 0 ? "wifi.slash" : "exclamationmark.icloud")
                        .font(.title2)
                        .foregroundStyle(AppBackground.secondaryInk)
                    Text("Couldn\u{2019}t load your list")
                        .font(.headline)
                    Text(problem.message)
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button {
                        Haptics.tap()
                        Task { await SupabaseSync.sync(context: context) }
                    } label: {
                        Text("Retry")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { ThemeFill(color: AppBackground.base) }
                .transition(.opacity)
            }
        }
    }

    /// Everything that runs when the app comes to the front.
    private func becameActive() {
        dayOfMonth = Calendar.current.component(.day, from: Date())
        // A reminder tap that landed before the UI existed (cold start).
        if let pending = ItemGate.pending {
            openItem(pending)
        }
        takeVisualHandoff()
        let claimedURLs = drainInbox()
        OfflineDrafts.watch(context: context)
        Task { await OfflineDrafts.resume(context: context) }
        let listed = items.filter { !$0.isTrashed }
        #if !APP_EXTENSION
        Task { await LiveDay.refresh(items: listed) }
        Task { await WidgetTip.refresh(items: listed) }
        #endif
        SavedURLIndex.rebuild(from: listed, extraURLs: claimedURLs)
        SpotlightIndex.sync(items: listed)
        // Fill the in-memory image cache from disk before the cards
        // need it — off the main thread, so the launch animation never
        // competes with a dozen JPEG decodes. Only the first screenful:
        // warming the whole library once held every decoded image in
        // RAM at once, and the rest loads lazily as it scrolls in.
        ImageStore.prewarm(prewarmURLs)
        // Backfill runs after the pull, not before — on a fresh install
        // the library is empty until the first sync lands.
        Task {
            await SupabaseSync.sync(context: context)
            // Anything new the pull brought in warms up too.
            ImageStore.prewarm(prewarmURLs)
            await ThumbnailBackfill.run(context: context)
            // The widget's snapshot rebuilds after the pull, so it
            // rotates through the freshest library.
            WidgetStore.sync(items: items.filter { !$0.isTrashed })
            offerFollowUp()
            #if !APP_EXTENSION
            await SecondSaveNudge.refresh(items: items)
            #endif
            await LocationBackfill.run(context: context)
        }
        Task { await MembersStore.shared.refresh() }
        Task { await GroupStore.shared.refresh() }
        // Home first: it's the clock every time label below is read on.
        Task { await HomeStore.shared.refresh() }
    }

    /// Brings the share extension's (and Siri's) saves in. One past
    /// today's adds or a full free category stays parked: the drawer asks
    /// once, and it lands by itself as soon as there's room — tomorrow,
    /// for a full day — or Plus.
    @discardableResult
    private func drainInbox() -> [String] {
        // Same rule as the share sheet's "already saved": a deleted save
        // doesn't count, and one that just landed does.
        var existing = Set(items.filter { !$0.isTrashed }.compactMap { $0.url.map(SavedURLIndex.normalize) })
        var claimed: [Item] = []
        var claimedURLs: [String] = []
        var parked: [(file: String, reason: PlusReason, item: Item)] = []
        // A foreign library is about to be replaced — leave the files
        // so they can land once this account's store is in place.
        if !group.libraryIsForeign {
            for claim in SharedInbox.claim(for: SupabaseAuth.shared.userId) {
                let save = claim.save
                if save.allowDuplicate != true, save.urlIsTheirs,
                   let url = save.url, existing.contains(SavedURLIndex.normalize(url)) {
                    SharedInbox.acknowledge(claim)
                    continue
                }
                let item = Item(pending: save)
                if DailyCap.isFull(adding: item, context: context) {
                    parked.append((claim.file.lastPathComponent, .daily, item))
                    continue
                }
                if !item.isDone, let full = CategoryCap.overflow(item, context: context) {
                    parked.append((claim.file.lastPathComponent, .category(full), item))
                    continue
                }
                // Shared on an earlier day, landing now: one of today's adds.
                if item.createdAt < DailyCap.startOfToday { item.createdAt = .now }
                if item.createdBy == nil { item.createdBy = SupabaseAuth.shared.userId }
                item.updatedBy = SupabaseAuth.shared.userId
                // Ahead of the sync cursor, so the regular push carries it
                // even if the announce below doesn't land.
                item.updatedAt = .now
                context.insert(item)
                do {
                    try context.save()
                    SharedInbox.acknowledge(claim)
                    claimed.append(item)
                    if let url = save.url {
                        claimedURLs.append(url)
                        existing.insert(SavedURLIndex.normalize(url))
                    }
                } catch {
                    context.delete(item)
                    try? context.save()
                }
            }
        }
        if !claimed.isEmpty {
            // They've found the share sheet; no need to point at it.
            ShareTip.hasShared = true
            // Show where the newest one went.
            if let last = claimed.last { undoBin.land(last.id) }
            let ids = claimed.map(\.id)
            Task {
                for id in ids {
                    guard let item = context.item(id) else { continue }
                    await SupabaseSync.announceSave(item)
                }
            }
        }
        let asked = SharedInbox.asked
        if let fresh = parked.first(where: { !asked.contains($0.file) }), !captureOpen {
            SharedInbox.setAsked(parked.map(\.file))
            inboxAsk = ParkedAsk(id: fresh.file, reason: fresh.reason, item: fresh.item)
        }
        return claimedURLs
    }

    /// A card landing on the other tab: go there, so the lift is seen.
    private func followLanding(_ id: UUID?) {
        guard let id, let item = items.first(where: { $0.id == id }), !item.isDone else { return }
        let target = item.isEvent ? 0 : 1
        if tab != target { withAnimation(.snappy) { tab = target } }
    }

    /// About three seconds on screen, and said aloud. A newer one replaces
    /// it, and gets its own three seconds.
    private func showBanner(_ message: String) {
        banner = message
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if banner == message { banner = nil }
        }
    }

    private func announceUndo(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private static let visualHandoffs = NotificationCenter.default.publisher(for: .cwgCaptureImage)
        .merge(with: NotificationCenter.default.publisher(for: .cwgSearchSaves))

    /// CWG_VISUAL is only set by automated test runs: a picture file read
    /// the way Visual Intelligence's frames are, then handed in.
    private func readVisualProbe() async {
        #if !APP_EXTENSION
        guard let path = ProcessInfo.processInfo.environment["CWG_VISUAL"],
              let picture = UIImage(contentsOfFile: path)?.cgImage
        else { return }
        try? await Task.sleep(for: .seconds(1.5))
        let seen = await VisualCapture.read(picture)
        print("CWG_VISUAL read \(seen.lines) matched \(SaveLibrary.matching(seen: seen.lines).map(\.title))")
        VisualCapture.hand(seen)
        #endif
    }

    /// Visual Intelligence or a suggestion chip handed something over: a
    /// picture or link opens the composer on it; a search moves to its
    /// tab, where the list opens it.
    private func takeVisualHandoff() {
        if CaptureGate.pendingImage != nil || CaptureGate.pendingPick != nil || CaptureGate.pendingCard != nil
            || CaptureGate.pendingOpen {
            CaptureGate.pendingOpen = false
            if captureOpen {
                // A composer already open keeps what's being typed there.
                CaptureGate.pendingImage = nil
                CaptureGate.pendingPick = nil
                CaptureGate.pendingCard = nil
            } else {
                deepLinked = nil
                captureOpen = true
            }
        }
        if let search = SearchGate.pending {
            deepLinked = nil
            let target = search.kind == Item.Kind.place ? 1 : 0
            if tab != target { tab = target }
        }
    }

    private func openOwnLink(_ url: URL) {
        guard url.scheme == "canwego" else { return }
        if url.host() == "add" {
            CaptureGate.pendingOpen = true
            takeVisualHandoff()
        } else if url.host() == "item", let id = UUID(uuidString: url.lastPathComponent) {
            openItem(id)
        }
    }

    private func openShared(_ token: String) {
        ShareGate.pendingToken = nil
        Task {
            do {
                guard let card = try await SaveLink.card(token: token) else {
                    sharedFailure = SharedFailure(token: token, reason: .missing)
                    return
                }
                CaptureGate.pendingCard = card
                takeVisualHandoff()
            } catch {
                let offline = error is URLError && (OfflineDrafts.isOffline(error) || !syncStatus.online)
                sharedFailure = SharedFailure(token: token, reason: offline ? .offline : .failed)
            }
        }
    }

    /// Deep link from a notification, the widget or Spotlight: present the
    /// item if it exists. It may have been deleted since — then say so,
    /// rather than a tap that appears to do nothing. One this phone hasn't
    /// seen yet (a partner's, just added) waits for a pull first.
    private func openItem(_ id: UUID) {
        ItemGate.pending = nil
        if let match = items.first(where: { $0.id == id }) {
            if match.isTrashed { goneItem = true } else { deepLinked = match }
            return
        }
        Task {
            await SupabaseSync.sync(context: context)
            let deadline = Date.now.addingTimeInterval(8)
            while SyncStatus.shared.syncing, Date.now < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
            if let match = context.item(id), !match.isTrashed { deepLinked = match } else { goneItem = true }
        }
    }

    /// One glass capsule per undoable act, stacked when both are live.
    private func undoToast(
        _ message: String, again: (() -> Void)? = nil, undo: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 14) {
            Text(message)
                .font(.subheadline)
                .lineLimit(2)
            if let again {
                Button {
                    Haptics.success()
                    again()
                } label: {
                    Label("Again", systemImage: "arrow.trianglehead.2.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.onProminent)
                        .padding(.horizontal, 4)
                }
                .prominentGlass()
                .accessibilityLabel("Keep it in rotation")
                .transition(.opacity)
            }
            UndoButton(seconds: UndoBin.window, reduceMotion: reduceMotion) {
                Haptics.tap()
                undo()
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    /// The first few screenfuls of images, in the exact order the lists
    /// show them: the Events page (the landing tab) section by section,
    /// then Places. A card-tier photo and its quarter-size melt are ~1 MB,
    /// so this stays well inside the cache; the rest loads as it scrolls in.
    /// The place the Again? sheet is asking about, while it still exists.
    private var againItem: Binding<Item?> {
        Binding(
            get: { undoBin.asking.flatMap { id in items.first { $0.id == id && !$0.isTrashed } } },
            set: { if $0 == nil { undoBin.asking = nil } }
        )
    }

    private var prewarmURLs: [URL] { Self.prewarmURLs(items) }

    static func prewarmURLs(_ items: [Item]) -> [URL] {
        let active = items.filter { !$0.isTrashed && !$0.isDone && !$0.isMissed }
        let events = LibraryView.eventSections(
            LibraryView.ordered(active.filter(\.isEvent), kind: Item.Kind.event)
        ).flatMap(\.1)
        let places = LibraryView.ordered(active.filter(\.isPlace), kind: Item.Kind.place)
        return Array(
            (events + places)
                .compactMap { $0.imageUrl.flatMap(URL.init(string:)) }
                .prefix(40)
        )
    }

    /// `9.calendar`, `24.calendar`, … — SF Symbols ships one per day.
    private var eventsGlyph: String {
        (1...31).contains(dayOfMonth) ? "\(dayOfMonth).calendar" : "calendar"
    }

    private let addTab = 2
    private static let addTitle = "Add something"

    /// Add is a tab so it can sit in the system glass; choosing it must
    /// not actually land on that tab.
    ///
    /// The tab bar controller has already moved to Add by the time this
    /// setter runs, and SwiftUI only pushes a selection back to UIKit when
    /// its own state changes — refusing the value here (`return` without
    /// writing `tab`) left UIKit sitting on the empty Add page, which was
    /// the black screen behind the capture sheet. So the value is
    /// accepted and immediately handed back in `onChange(of: tab)`; both
    /// happen in one update, before the Add page is ever installed.
    private var addAwareTab: Binding<Int> {
        Binding(
            get: { tab },
            set: { new in
                if new == addTab {
                    Haptics.tap()
                    captureOpen = true
                    tab = addTab
                    return
                }
                if new == tab {
                    NotificationCenter.default.post(name: .cwgScrollToTop, object: nil)
                    return
                }
                tab = new
            }
        )
    }
}

/// The undo arrow in a circle lightly tinted with the theme's accent, its
/// outline draining over the window it's good for — how long you have,
/// without a number. Holds a full ring under Reduce Motion.
private struct UndoButton: View {
    let seconds: Double
    let reduceMotion: Bool
    let action: () -> Void
    @State private var shownAt = Date.now

    var body: some View {
        Button(action: action) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                let elapsed = context.date.timeIntervalSince(shownAt)
                let remaining = reduceMotion ? 1 : max(0, 1 - elapsed / seconds)
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
                    .background(AppBackground.accent.opacity(0.28), in: .circle)
                    .overlay(
                        Circle()
                            .trim(from: 0, to: remaining)
                            .stroke(AppBackground.ink.opacity(0.55), style: .init(lineWidth: 1.5, lineCap: .round))
                            // Trim runs from three o'clock; turned so the
                            // ring starts at the top and drains from there.
                            .rotationEffect(.degrees(-90))
                    )
                    // A 44pt target around the 32pt ring, taking no room.
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
        }
        .buttonStyle(.plain)
        .padding(-6)
        .accessibilityLabel("Undo")
        .onAppear { shownAt = .now }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: Item.self, inMemory: true)
}

extension Notification.Name {
    /// A short message for the bottom of the screen; object is the String.
    /// Posted from anywhere, shown by `ContentView` like an undo toast.
    static let cwgBanner = Notification.Name("cwgBanner")
}

/// A save link that didn't open, and what to say about it.
private struct SharedFailure {
    enum Reason { case missing, offline, failed }
    let token: String
    let reason: Reason

    var title: String {
        switch reason {
        case .missing: "This save isn\u{2019}t here"
        case .offline: "You\u{2019}re offline"
        case .failed: "Couldn\u{2019}t open this save"
        }
    }

    var message: String {
        switch reason {
        case .missing: "It may have been deleted, or the link is incomplete. Ask whoever sent it to share it again."
        case .offline: "Try again when you\u{2019}re back."
        case .failed: "Something went wrong on our side. Try again in a moment."
        }
    }
}

/// A parked save the Plus drawer is asking about, by inbox file.
struct ParkedAsk: Identifiable {
    let id: String
    let reason: PlusReason
    /// The save itself, on top of the drawer's stack. Not in the store.
    let item: Item?
}
