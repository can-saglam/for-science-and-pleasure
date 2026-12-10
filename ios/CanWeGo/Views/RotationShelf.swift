import SwiftUI
import UniformTypeIdentifiers

/// The places you keep going back to, across the top of Places: a
/// bookmark shelf, not a tally. Past `shown` it ends in a tile that opens
/// them all as a list.
struct RotationShelf: View {
    let places: [Item]
    let open: (Item) -> Void
    let showAll: () -> Void
    /// Moves a place to where another is, while one is dragged. Nil when
    /// the order isn't the user's (sorted by distance).
    var reorder: ((UUID, UUID) -> Void)?
    /// Keeps a place dropped on the shelf from To Try, where it was let
    /// go (before the place it landed on), or first.
    var keep: ((UUID, UUID?) -> Void)?
    /// With nothing kept yet: the places the shelf offers once it's opened.
    var candidates: [Item] = []
    /// Finds a place dropped on the shelf, so its tile is drawn as the card
    /// lands rather than once the list has caught up.
    var resolve: ((UUID) -> Item?)?
    /// How many are in To Try, the list a tile can be dragged back down to.
    var toTry = 0
    /// Out of rotation, into To Try at this place in it.
    var takeBack: ((Int) -> Void)?

    static let shown = 10
    /// The shelf's row in the list, for scrolling a landing into view.
    static let row = "rotation-shelf"

    @State private var undoBin = UndoBin.shared
    /// Folded or not, kept between launches: the shelf is the first thing
    /// on Places, and someone who folds it wants it to stay out of the way.
    @AppStorage("rotationShelfOpen") private var savedOpen = true
    /// Drawn from, so folding animates: a stored value changes outside the
    /// animation it was set in.
    @State private var isOpen = UserDefaults.standard.object(forKey: "rotationShelfOpen") as? Bool ?? true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale

    /// Nothing kept: the shelf waits folded, whatever `isOpen` says, and
    /// opens on the places that could go on it.
    @State private var emptyOpen = false
    /// The place whose + was just tapped, while the others step back.
    @State private var keeping: UUID?
    @State private var keptBadgeGone = false
    /// The kept place drawn over the shelf for the moment the shelf takes
    /// over from the row it was picked in, so nothing blinks.
    @State private var handoff: Item?
    @State private var candidateScroll = ScrollPosition(edge: .leading)
    /// A To Try place brought over the empty shelf: the heading lights up
    /// to take it. Nothing moves while it's held, as the list can't animate
    /// under a drag; the shelf opens on it once it's let go.
    @State private var overHeading = false
    @State private var overBody = false
    private var targeted: Bool { overHeading || overBody }
    /// There were places on the shelf until just now. Cleared a beat after
    /// the last one leaves, so the shelf stays while its tile goes and
    /// folds after: still set on the first frame without them, which a
    /// flag raised on noticing they've gone wouldn't be.
    @State private var hadPlaces = false
    @State private var drag = ShelfDrag.shared
    /// The folded part's tiles drawn: they go ahead of the fold, and come
    /// in once the list has made room, so nothing slides over them.
    @State private var tilesShown = true
    /// A place let go over the empty shelf, in flight to where its tile
    /// goes: the tile stays hidden under it until it's there.
    @State private var arriving: UUID?

    private var full: Bool { places.count > Self.shown }
    private var empty: Bool { places.isEmpty }
    private var showsShelf: Bool { isOpen && (!empty || hadPlaces) }
    private var showsCandidates: Bool { empty && !hadPlaces && (emptyOpen || keeping != nil) }
    private var expanded: Bool { showsShelf || showsCandidates }
    private var motion: Animation? { reduceMotion ? nil : .snappy }

    private func toggle() {
        Haptics.tap()
        guard expanded, !reduceMotion else {
            withAnimation(motion) {
                if empty { emptyOpen.toggle() } else { isOpen.toggle() }
            }
            return
        }
        // Folding: the tiles go first, then the list closes up.
        withAnimation(.easeOut(duration: 0.1)) { tilesShown = false }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.08))
            withAnimation(motion) {
                if empty { emptyOpen = false } else { isOpen = false }
            }
        }
    }

    /// Two rows of the list, the heading and what it folds, so folding is
    /// the list inserting and removing a row, which it animates cleanly,
    /// rather than one row changing height, which it doesn't.
    var body: some View {
        heading
            .id(Self.row)
            .shelfRow()
            .overlay { sensor($overHeading, below: true) }
            .onChange(of: empty) { _, now in
                guard now else { hadPlaces = true; return }
                Task { @MainActor in
                    // Dragged down to To Try, it's on its way to where its card
                    // will be once the shelf has folded: they go together.
                    // Otherwise the tile goes, then the room it took.
                    if !reduceMotion, isOpen, !drag.returning {
                        try? await Task.sleep(for: .seconds(0.25))
                    }
                    guard empty else { return }
                    withAnimation(motion) { hadPlaces = false }
                }
            }
            .onChange(of: targeted) { _, over in
                if over { Haptics.selection() }
            }
            .onAppear {
                hadPlaces = !empty
                tilesShown = expanded
            }
            .onChange(of: isOpen) { _, open in savedOpen = open }
            // Unfolding: the list makes room, then the tiles come in.
            .onChange(of: expanded) { _, now in
                guard now else { tilesShown = false; return }
                guard arriving == nil else { return }
                guard !reduceMotion else { tilesShown = true; return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.15))
                    withAnimation(.easeOut(duration: 0.2)) { tilesShown = true }
                }
            }
            // Kept while folded: open it, so the landing is seen.
            .onChange(of: undoBin.landed) { _, id in
                guard let id, !isOpen, places.contains(where: { $0.id == id }) else { return }
                withAnimation(motion) { isOpen = true }
            }
        if expanded {
            ZStack(alignment: .topLeading) {
                if showsShelf {
                    shelf
                        .transition(handoff == nil ? .opacity : .identity)
                } else {
                    candidateRow
                        .transition(handoff == nil ? .opacity : .identity)
                }
                if let handoff {
                    stand(in: handoff)
                        .transition(.identity)
                }
            }
            .opacity(tilesShown ? 1 : 0)
            // The same gap under the heading as To Try leaves above its cards.
            .padding(.top, 18)
            .background { listHook }
            .shelfRow()
            .overlay { sensor($overBody, below: false) }
        }
    }

    /// Tiles dragged down to To Try go through this: see `ListDropHook`.
    @ViewBuilder
    private var listHook: some View {
        if let takeBack, !empty {
            ListDropHook(
                toTry: toTry,
                last: places.count == 1,
                resolve: { id in places.first { $0.id == id } },
                cardSize: cardSize,
                takeBack: takeBack
            )
        }
    }

    /// The To Try card a tile becomes on its way back down: how big, so
    /// it goes to the card's middle.
    @MainActor
    private func cardSize(_ item: Item, width: CGFloat) -> CGSize? {
        let host = UIHostingController(rootView: ItemCard(item: item).environment(\.dynamicTypeSize, typeSize))
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return size.height > 0 ? size : nil
    }

    /// Only while empty, over the whole of it: a place from To Try let go
    /// here is kept. UIKit's, as the list's own drop handling would take it
    /// first; in front, but touches go through to what's under it.
    @ViewBuilder
    private func sensor(_ over: Binding<Bool>, below: Bool) -> some View {
        if empty, keep != nil {
            DropSensor(
                over: over,
                below: below,
                warm: warm,
                tile: tileImage,
                drop: keepDropped,
                settled: settled
            )
        }
    }

    /// As it's let go: the list makes room under the heading while the
    /// card flies there and turns into the tile.
    private func keepDropped(_ id: UUID) {
        guard let keep else { return }
        if !reduceMotion { arriving = id }
        emptyOpen = false
        withAnimation(motion) { isOpen = true }
        keep(id, nil)
        if reduceMotion { UndoBin.shared.land(id) }
    }

    /// The card's there: the tile takes over from it where it stopped.
    private func settled() {
        guard let id = arriving else { return }
        arriving = nil
        tilesShown = true
        UndoBin.shared.land(id)
    }

    /// The place held over the empty shelf: its photo or map, ready for
    /// the tile that's drawn as it's let go.
    private func warm(_ id: UUID) {
        guard let item = resolve?(id) else { return }
        if let url = item.imageUrl.flatMap(URL.init(string:)) {
            ImageStore.prewarm([url])
        } else if let lat = item.lat, let lng = item.lng {
            MapCrop.warm(
                lat: lat, lng: lng,
                size: CGSize(width: TileSize.width(typeSize), height: TileSize.height),
                dark: !AppBackground.theme.isLight,
                scale: displayScale
            )
        }
    }

    /// The tile the card turns into on its way to the shelf.
    @MainActor
    private func tileImage(_ id: UUID) -> UIImage? {
        guard let item = resolve?(id) else { return nil }
        let renderer = ImageRenderer(
            content: RotationTile(item: item, open: {})
                .environment(\.dynamicTypeSize, typeSize)
        )
        renderer.proposedSize = ProposedViewSize(width: TileSize.width(typeSize), height: nil)
        renderer.scale = displayScale
        renderer.isOpaque = false
        return renderer.uiImage
    }

    /// The line folds the shelf, as Archive's does, chevron on the right.
    /// All sits just before it, on the same line, so the shelf doesn't
    /// move when it fills up.
    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Button(action: toggle) {
                // In line with the cards; the header adds its own 4.
                SectionHeader(title: "In rotation", count: empty ? nil : places.count)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Collapse" : "Expand")

            if full && isOpen && !empty {
                Button {
                    Haptics.tap()
                    showAll()
                } label: {
                    Text("All")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .padding(14)
                        .contentShape(.rect)
                        .padding(-14)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
                .accessibilityLabel("All \(places.count) in rotation")
            }

            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBackground.secondaryInk)
                    .rotationEffect(.degrees(expanded || targeted ? 90 : 0))
                    .padding(14)
                    .contentShape(.rect)
                    .padding(-14)
            }
            .buttonStyle(.plain)
            // The title already folds it for VoiceOver.
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .background {
            // Lit while a place is held over the empty shelf.
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(AppBackground.ink.opacity(targeted ? 0.1 : 0))
                .strokeBorder(AppBackground.ink.opacity(targeted ? 0.45 : 0), lineWidth: 1.5)
                .padding(.horizontal, 8)
        }
        .scaleEffect(targeted ? 1.02 : 1)
        .padding(.vertical, -6)
        .padding(.horizontal, 20)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: targeted)
    }

    /// UIKit's collection view, for the system's own reordering: the same
    /// lift, haptics, making way, edge scrolling and settle as the cards
    /// below get from the list. Its height is the tallest tile's, measured
    /// from their words alone so no photo or map is drawn twice.
    private var shelf: some View {
        let shownPlaces = Array(places.prefix(Self.shown))
        return ZStack(alignment: .topLeading) {
            ForEach(shownPlaces) { TileSizer(item: $0) }
        }
        .hidden()
        // Its last tile just gone: the room stays until the shelf folds.
        .frame(minHeight: shownPlaces.isEmpty ? TileSize.height : nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            ShelfCollection(
                places: shownPlaces,
                total: places.count,
                full: full,
                landed: undoBin.landed,
                tileWidth: TileSize.width(typeSize),
                open: open,
                showAll: showAll,
                reorder: reorder,
                keep: keep.map { keep in
                    { id, before in
                        // Folded before it was emptied: a place dropped in
                        // keeps the shelf open to land on.
                        isOpen = true
                        keep(id, before)
                    }
                },
                resolve: resolve
            )
        }
    }

    // MARK: Nothing kept yet

    /// The places that could go on the shelf, dimmed, each with a + to
    /// keep it. The one kept brightens and slides to the front as the rest
    /// step back, then the shelf proper takes over from it.
    private var candidateRow: some View {
        let shown = keeping.map { id in candidates.filter { $0.id == id } } ?? candidates
        return ZStack(alignment: .topLeading) {
            ForEach(shown) { TileSizer(item: $0) }
        }
        .hidden()
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(shown) { item in
                        CandidateTile(
                            item: item,
                            kept: keeping == item.id,
                            badgeGone: keeping == item.id && keptBadgeGone,
                            open: { open(item) },
                            keep: { keepCandidate(item) }
                        )
                        .frame(maxHeight: .infinity)
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .opacity.combined(with: .scale(scale: 0.9))
                        ))
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .scrollPosition($candidateScroll)
            .scrollDisabled(keeping != nil)
        }
    }

    /// The kept place where the shelf's first tile will be: the picture
    /// the shelf takes over from.
    private func stand(in item: Item) -> some View {
        RotationTile(item: item, open: {})
            .frame(maxHeight: .infinity)
            .padding(.leading, 20)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func keepCandidate(_ item: Item) {
        guard keeping == nil, let keep else { return }
        Haptics.tap()
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.42)) {
            keeping = item.id
            candidateScroll.scrollTo(edge: .leading)
        }
        Task { @MainActor in
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(0.42))
                withAnimation(.easeOut(duration: 0.14)) { keptBadgeGone = true }
                try? await Task.sleep(for: .seconds(0.14))
            }
            // Drawn in place first, so the row can go without a fade.
            handoff = item
            isOpen = true
            try? await Task.sleep(for: .milliseconds(30))
            keep(item.id, nil)
            // Long enough for the shelf's first frame, short of its lift.
            try? await Task.sleep(for: .seconds(0.2))
            handoff = nil
            keeping = nil
            keptBadgeGone = false
            emptyOpen = false
        }
    }
}

private extension View {
    /// Edge to edge, nothing drawn behind: the shelf sets its own margins.
    func shelfRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
    }
}

/// A place offered to an empty shelf: its tile, dimmed and outlined in
/// dashes, with a + in the corner to keep it. Tapping the rest opens it.
private struct CandidateTile: View {
    let item: Item
    let kept: Bool
    let badgeGone: Bool
    let open: () -> Void
    let keep: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    }

    var body: some View {
        RotationTile(item: item, open: open)
            .opacity(kept ? 1 : 0.5)
            .overlay {
                if !kept {
                    shape
                        .strokeBorder(AppBackground.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !badgeGone {
                    Button(action: keep) {
                        Image(systemName: kept ? "checkmark" : "plus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppBackground.base)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 26, height: 26)
                            .background(AppBackground.ink, in: .circle)
                            .scaleEffect(kept ? 1.12 : 1)
                            // A full-size target round the small mark.
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(2)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .contentShape(shape)
            .onTapGesture {
                Haptics.tap()
                open()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
            .accessibilityActions {
                Button("Keep in rotation", action: keep)
            }
    }
}

/// A patch that takes a place from To Try: says when one is over it, and
/// keeps it if it's let go there.
private struct DropSensor: UIViewRepresentable {
    @Binding var over: Bool
    /// Over the heading, with the tile's place under it; else over the
    /// folded part, the tile's place inside it.
    let below: Bool
    let warm: (UUID) -> Void
    let tile: (UUID) -> UIImage?
    let drop: (UUID) -> Void
    /// The card's flight is over.
    let settled: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = DragOnlyView()
        view.backgroundColor = .clear
        view.addInteraction(UIDropInteraction(delegate: context.coordinator))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.sensor = self
    }

    @MainActor
    final class Coordinator: NSObject, UIDropInteractionDelegate {
        var sensor: DropSensor?

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            ShelfDrag.shared.id != nil
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            UIDropProposal(operation: session.allowsMoveOperation ? .move : .copy)
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
            sensor?.over = true
            if let id = ShelfDrag.shared.id { sensor?.warm(id) }
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
            sensor?.over = false
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
            sensor?.over = false
            // In case nothing flew.
            if flight == nil { settle() }
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            guard let id = ShelfDrag.shared.id else { return }
            dropped = id
            ShelfDrag.shared.id = nil
            sensor?.over = false
            if let view = interaction.view, let window = view.window, let sensor,
               !UIAccessibility.isReduceMotionEnabled, let image = sensor.tile(id) {
                // In line with the cards, under the same gap as To Try's.
                let top: CGFloat = (sensor.below ? view.bounds.maxY : 0) + 18
                let spot = view.convert(
                    CGPoint(x: 20 + image.size.width / 2, y: top + image.size.height / 2),
                    to: window
                )
                fly(image, from: session.location(in: window), to: spot, in: window)
            }
            // Keeping it takes this patch away, as the shelf's no longer
            // empty: after the system's done asking it about the drop.
            let drop = sensor?.drop
            DispatchQueue.main.async { drop?(id) }
        }

        /// The place let go here, until its tile has taken over.
        private var dropped: UUID?
        /// The tile on its way, over everything, while the list makes room
        /// under it.
        private var flight: UIView?

        /// The card fades where it was let go (the system's own drop) as its
        /// tile grows out of it and goes to its place on the shelf.
        private func fly(_ image: UIImage, from start: CGPoint, to end: CGPoint, in window: UIWindow) {
            let tile = UIImageView(image: image)
            tile.bounds = CGRect(origin: .zero, size: image.size)
            tile.center = start
            tile.alpha = 0
            tile.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
            tile.layer.shadowColor = UIColor.black.cgColor
            tile.layer.shadowOpacity = 0.3
            tile.layer.shadowRadius = 14
            tile.layer.shadowOffset = CGSize(width: 0, height: 8)
            tile.layer.shadowPath = UIBezierPath(roundedRect: tile.bounds, cornerRadius: Radius.card).cgPath
            window.addSubview(tile)
            flight = tile

            UIView.animate(withDuration: 0.12) { tile.alpha = 1 }
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.86,
                           initialSpringVelocity: 0, options: [.allowUserInteraction]) {
                tile.center = end
                tile.transform = .identity
            } completion: { _ in
                self.settle()
                // A frame for the shelf to draw its tile under this one.
                DispatchQueue.main.async {
                    tile.removeFromSuperview()
                    if self.flight === tile { self.flight = nil }
                }
            }
            let shadow = CABasicAnimation(keyPath: "shadowOpacity")
            shadow.fromValue = 0.3
            shadow.toValue = 0
            shadow.duration = 0.5
            tile.layer.add(shadow, forKey: "settle")
            tile.layer.shadowOpacity = 0
        }

        private func settle() {
            guard dropped != nil else { return }
            dropped = nil
            sensor?.settled()
        }
    }
}

/// The places list's drop handling, for tiles off the shelf. The list
/// would take one as a copy, with the + badge that says so, and only
/// where it already has cards; this takes it as the move it is, anywhere
/// under the shelf, and lands it as the card it becomes. Everything else
/// still goes to the list: it stands in front of the list's own delegate
/// and passes on what isn't a tile.
private struct ListDropHook: UIViewRepresentable {
    let toTry: Int
    /// The shelf's last tile: taking it folds the shelf.
    let last: Bool
    let resolve: (UUID) -> Item?
    let cardSize: (Item, CGFloat) -> CGSize?
    let takeBack: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> HookView {
        let view = HookView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: HookView, context: Context) {
        context.coordinator.hook = self
        context.coordinator.install(from: view)
    }

    static func dismantleUIView(_ view: HookView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    final class HookView: UIView {
        weak var coordinator: Coordinator?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.install(from: self)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDropDelegate {
        var hook: ListDropHook?
        private weak var list: UICollectionView?
        /// The list's own, which everything but a tile goes on to. Kept
        /// here as well as by the list, which holds its delegate weakly.
        private var original: (any UICollectionViewDropDelegate)?
        /// The shelf's row, whose foot is where To Try begins.
        private weak var row: UIView?
        /// Where in To Try the tile would go if let go now.
        private var index = 0

        func install(from view: UIView) {
            row = view
            var next = view.superview
            while let candidate = next, !(candidate is UICollectionView) { next = candidate.superview }
            guard let found = next as? UICollectionView else { return }
            if found.dropDelegate !== self {
                original = found.dropDelegate
                found.dropDelegate = self
            }
            list = found
        }

        func uninstall() {
            if let list, list.dropDelegate === self { list.dropDelegate = original }
        }

        // Anything not a tile: the list's.
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || (original?.responds(to: selector) ?? false)
        }

        override func forwardingTarget(for selector: Selector!) -> Any? {
            original
        }

        private var tile: UUID? { ShelfDrag.shared.tile }

        /// The shelf's row, as the list counts its rows, and its foot.
        private func shelf(in view: UICollectionView) -> (path: IndexPath?, foot: CGFloat)? {
            guard let row else { return nil }
            var cell: UIView? = row
            while let next = cell, !(next is UICollectionViewCell) { cell = next.superview }
            let path = (cell as? UICollectionViewCell).flatMap { view.indexPath(for: $0) }
            return (path, row.convert(row.bounds, to: view).maxY)
        }

        /// To Try's cards, as the list counts its rows: just after its
        /// heading, which is just after the shelf.
        private func cards(in view: UICollectionView) -> Range<Int>? {
            guard let hook, let path = shelf(in: view)?.path else { return nil }
            let first = path.item + 2
            return first..<(first + hook.toTry)
        }

        func collectionView(_ view: UICollectionView, canHandle session: UIDropSession) -> Bool {
            if tile != nil { return true }
            return original?.collectionView?(view, canHandle: session) ?? true
        }

        func collectionView(_ view: UICollectionView, dropSessionDidEnter session: UIDropSession) {
            guard tile == nil else { return }
            original?.collectionView?(view, dropSessionDidEnter: session)
        }

        func collectionView(_ view: UICollectionView, dropSessionDidExit session: UIDropSession) {
            guard tile == nil else { return }
            original?.collectionView?(view, dropSessionDidExit: session)
        }

        func collectionView(_ view: UICollectionView, dropSessionDidEnd session: UIDropSession) {
            guard tile == nil else { return }
            original?.collectionView?(view, dropSessionDidEnd: session)
        }

        func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                            withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal {
            guard tile != nil else {
                return original?.collectionView?(view, dropSessionDidUpdate: session, withDestinationIndexPath: destination)
                    ?? UICollectionViewDropProposal(operation: .cancel)
            }
            // Over the shelf's own row, it's the shelf's to move.
            guard let shelf = shelf(in: view), session.location(in: view).y > shelf.foot else {
                return UICollectionViewDropProposal(operation: .cancel)
            }
            // Among To Try's cards: a gap opens where it would go. Past
            // them, or with none, it goes in at the end.
            if let cards = cards(in: view), !cards.isEmpty, let destination,
               destination.section == shelf.path?.section, (cards.lowerBound...cards.upperBound).contains(destination.item) {
                index = destination.item - cards.lowerBound
                return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
            }
            index = hook?.toTry ?? 0
            return UICollectionViewDropProposal(operation: .move, intent: .unspecified)
        }

        func collectionView(_ view: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
            guard let id = tile else {
                original?.collectionView(view, performDropWith: coordinator)
                return
            }
            guard let hook, let drop = coordinator.items.first else { return }
            let item = hook.resolve(id)
            let at = index
            // The last on the shelf: it folds as the card goes, so the card
            // goes to where it'll be once it has.
            let folding = hook.last ? (row?.bounds.height ?? 0) : 0
            if let item, !item.isDone, !UIAccessibility.isReduceMotionEnabled,
               let size = hook.cardSize(item, view.bounds.width - 40),
               let center = landing(for: size, at: at, in: view) {
                // Into where its card will be, shrinking away as the list
                // fades the card in there. The system's drawing of it stays
                // up a good while after it's done, so it goes all the way.
                coordinator.drop(drop.dragItem, to: UIDragPreviewTarget(
                    container: view,
                    center: CGPoint(x: center.x, y: center.y - folding),
                    transform: CGAffineTransform(scaleX: 0.02, y: 0.02)
                ))
            } else {
                // Off to Archive, which is further down: it goes where it's
                // let go, all the way down for the same reason.
                coordinator.drop(drop.dragItem, to: UIDragPreviewTarget(
                    container: view,
                    center: coordinator.session.location(in: view),
                    transform: CGAffineTransform(scaleX: 0.02, y: 0.02)
                ))
            }
            // Until the shelf has heard its last tile's gone.
            ShelfDrag.shared.returning = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ShelfDrag.shared.returning = false }
            hook.takeBack(at)
        }

        /// Where the card's middle will be once the list has it: in the gap
        /// that opened for it, after To Try's last card, or under its new
        /// heading if it's the first.
        private func landing(for size: CGSize, at index: Int, in view: UICollectionView) -> CGPoint? {
            guard let shelf = shelf(in: view) else { return nil }
            let top: CGFloat
            if let cards = cards(in: view), !cards.isEmpty, let section = shelf.path?.section {
                let above = IndexPath(item: cards.lowerBound + index - 1, section: section)
                guard let frame = view.layoutAttributesForItem(at: above)?.frame else { return nil }
                top = frame.maxY
            } else {
                top = shelf.foot + Self.heading
            }
            // Each card's row has 5 above and below it.
            return CGPoint(x: view.bounds.midX, y: top + 5 + size.height / 2)
        }

        /// To Try's heading row, when it comes in with the card.
        private static let heading: CGFloat = 54
    }
}

/// Found by a drag looking for somewhere to drop, but not by a finger.
private final class DragOnlyView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let event, event.type == .touches || event.type == .hover { return nil }
        return super.hitTest(point, with: event)
    }
}

/// What's being dragged toward the shelf: a tile, or a place from To
/// Try. Cleared when the drag ends, however it ends.
@Observable
final class ShelfDrag {
    static let shared = ShelfDrag()
    var id: UUID?
    /// A tile lifted off the shelf, which To Try can take back.
    var tile: UUID?
    /// A tile just let go in To Try, on its way to its card's place there.
    var returning = false

    /// The drag's payload, which clears `id` when the system lets go of
    /// it: dropped, cancelled, or let go anywhere.
    func start(_ id: UUID) -> NSItemProvider {
        self.id = id
        let token = DragToken(object: id.uuidString as NSString)
        token.onEnd = { [weak self] in
            DispatchQueue.main.async {
                if self?.id == id { self?.id = nil }
            }
        }
        return token
    }
}

private final class DragToken: NSItemProvider {
    var onEnd: (() -> Void)?
    deinit { onEnd?() }
}

/// The tile size, shared so the All tile lines up with the places, and the
/// city's trending picks are the same cards as the shelf's.
enum TileSize {
    static let height: CGFloat = 164
    static func width(_ type: DynamicTypeSize) -> CGFloat { type.isAccessibilitySize ? 220 : 136 }
}

/// The shelf's height comes from its tallest tile: the words a tile
/// carries at this text size, in the tile's own width and padding.
private struct TileSizer: View {
    let item: Item

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .font(.display(.small))
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
            Text(" ").font(.footnote)
        }
        .padding(12)
        .frame(width: TileSize.width(typeSize), alignment: .leading)
        .frame(minHeight: TileSize.height)
    }
}

/// A tile on the shelf. Taps and moves are the collection view's; the
/// tile only draws, and gives VoiceOver the same moves as two actions.
private struct RotationTile: View {
    let item: Item
    var landed = false
    let open: () -> Void
    var earlier: (() -> Void)?
    var later: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var landings = 0

    private var width: CGFloat { TileSize.width(typeSize) }

    /// Where it is, else what it is.
    private var detail: String? {
        [item.area, item.category.map(Item.categoryLabel)].compactMap { $0?.isEmpty == false ? $0 : nil }.first
    }

    var body: some View {
        card
        .modifier(LandingLift(trigger: landings))
        .onAppear { if landed && landings == 0 { landings += 1 } }
        .onChange(of: landed) { _, now in if now { landings += 1 } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityActions {
            if let earlier { Button("Move earlier", action: earlier) }
            if let later { Button("Move later", action: later) }
            Button("Take out of rotation") { item.takeOutOfRotation() }
        }
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    }

    /// The card's colour: the theme's own card lift, the same for every
    /// place, so the shelf reads as one set.
    private var tint: Color {
        AppBackground.base.mix(with: AppBackground.theme.cardLiftColor, by: AppBackground.theme.cardLiftAmount)
    }

    /// The photo's two tones, from the theme: its lights and its shadows.
    private var toneHigh: Color {
        AppBackground.theme.isLight ? AppBackground.base.mix(with: .white, by: 0.35) : AppBackground.ink
    }
    private var toneLow: Color {
        AppBackground.theme.isLight
            ? AppBackground.ink.mix(with: AppBackground.base, by: 0.1)
            : AppBackground.base.mix(with: .black, by: 0.2)
    }

    /// A poster: the photo, toned in the theme, fills the card and melts
    /// into it at the foot, where the name sits.
    private var card: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .font(.display(.small))
                .foregroundStyle(AppBackground.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(width: width, alignment: .bottomLeading)
        .frame(minHeight: TileSize.height, maxHeight: .infinity, alignment: .bottom)
        .background {
            ZStack {
                tint
                photo
                    .grayscale(1)
                    .contrast(1.1)
                    .colorMultiply(toneHigh)
                    .overlay(Rectangle().fill(toneLow).blendMode(BlendMode.screen))
                    .compositingGroup()
                    .frame(width: width)
                    .clipped()
                LinearGradient(
                    stops: [.init(color: tint.opacity(0), location: 0.32), .init(color: tint, location: 0.7)],
                    startPoint: .top, endPoint: .bottom
                )
            }
        }
        .clipShape(cardShape)
        .overlay(cardShape.strokeBorder(AppBackground.hairline, lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if let plan = item.planPillText { PlanTag(text: plan).padding(7) }
        }
        // One picture, not a stack of layers: the shelf fading in, and the
        // list's own fade as it opens the row, fade each layer of what's
        // under them on its own, so the photo showed through the foot until
        // the fade was over.
        .drawingGroup()
        .contentShape(cardShape)
    }

    @ViewBuilder
    private var photo: some View {
        if let url = item.imageUrl.flatMap(URL.init(string:)) {
            CachedImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    item.accentColor.opacity(0.5)
                }
            }
        } else if let lat = item.lat, let lng = item.lng {
            // No photo: the streets round it, toned like one.
            MapCrop(
                lat: lat, lng: lng,
                size: CGSize(width: width, height: TileSize.height),
                dark: !AppBackground.theme.isLight,
                pin: AppBackground.theme.isLight ? .black : .white
            )
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            item.accentColor.opacity(0.5)
        }
    }
}

/// A tile's planned day, on its photo: as the cards' pill reads over a
/// picture, dark and solid.
private struct PlanTag: View {
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "calendar").imageScale(.small)
            Text(text).lineLimit(1)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.black.opacity(0.6), in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .fixedSize()
    }
}

/// The shelf's last tile once it's full: every place in rotation.
private struct AllTile: View {
    let count: Int
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .glassEffect(.regular, in: .circle)
                Text("All \(count)")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(AppBackground.ink)
            .frame(width: TileSize.width(typeSize) * 0.7)
            .frame(maxHeight: .infinity)
            .background(AppBackground.fill, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("All \(count) in rotation")
    }
}

/// Every place in rotation, as the list's own cards.
struct RotationListSheet: View {
    let places: [Item]
    let open: (Item) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(places) { item in
                    ItemCardRow(item: item) { open(item) }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .contentMargins(.top, 4, for: .scrollContent)
            .appBackground(AppBackground.sheet)
            .sheetTitle("In rotation") { dismiss() }
        }
        .foregroundStyle(AppBackground.ink)
        .appColorScheme()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// The shelf as UIKit's collection view. Reordering is the system's drag
/// and drop with "insert at destination", which is what a SwiftUI list's
/// onMove runs on: the tile lifts, the others make way, the shelf scrolls
/// at its edges and the tile settles where it's let go, all as iOS does
/// it elsewhere. A place dragged up from To Try drops in the same way.
private struct ShelfCollection: UIViewRepresentable {
    let places: [Item]
    let total: Int
    let full: Bool
    let landed: UUID?
    let tileWidth: CGFloat
    let open: (Item) -> Void
    let showAll: () -> Void
    let reorder: ((UUID, UUID) -> Void)?
    let keep: ((UUID, UUID?) -> Void)?
    let resolve: ((UUID) -> Item?)?
    /// Whether a place from To Try is over the shelf, for the empty slot.

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 10
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.showsHorizontalScrollIndicator = false
        view.alwaysBounceHorizontal = true
        view.contentInsetAdjustmentBehavior = .never
        // The lift and the landing grow past the row; neighbours past the
        // screen's edge are off it anyway.
        view.clipsToBounds = false
        view.dragInteractionEnabled = true
        context.coordinator.attach(view, to: self)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        context.coordinator.update(to: self)
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegateFlowLayout,
                             UICollectionViewDragDelegate, UICollectionViewDropDelegate {
        enum Cell: Hashable {
            case place(UUID)
            case all
        }

        /// Marks a drag that began on the shelf, so a drop knows a move
        /// from a place brought up from To Try.
        private static let shelfDrag = "rotation-shelf"

        private var shelf: ShelfCollection!
        private weak var view: UICollectionView?
        private var dataSource: UICollectionViewDiffableDataSource<Int, Cell>!
        private var byID: [UUID: Item] = [:]
        private var ids: [UUID] = []
        private var tileWidth: CGFloat = 0
        private var landed: UUID?
        private var total = 0
        /// Changes that came in mid-drag, applied once it's over.
        private var pending = false

        func attach(_ view: UICollectionView, to shelf: ShelfCollection) {
            self.view = view
            view.delegate = self
            view.dragDelegate = self
            view.dropDelegate = self

            let place = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [unowned self] cell, _, id in
                cell.backgroundConfiguration = .clear()
                cell.contentView.alpha = 1
                guard let item = byID[id] else { return }
                cell.contentConfiguration = UIHostingConfiguration { tile(for: item) }.margins(.all, 0)
            }
            let all = UICollectionView.CellRegistration<UICollectionViewCell, Cell> { [unowned self] cell, _, _ in
                cell.backgroundConfiguration = .clear()
                let count = total
                let showAll = shelf.showAll
                cell.contentConfiguration = UIHostingConfiguration { AllTile(count: count, action: showAll) }.margins(.all, 0)
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: view) { view, indexPath, cell in
                switch cell {
                case .place(let id): view.dequeueConfiguredReusableCell(using: place, for: indexPath, item: id)
                case .all: view.dequeueConfiguredReusableCell(using: all, for: indexPath, item: cell)
                }
            }
            update(to: shelf, animated: false)
        }

        func update(to shelf: ShelfCollection, animated: Bool = true) {
            self.shelf = shelf
            byID = Dictionary(shelf.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            guard let view else { return }

            if tileWidth != shelf.tileWidth {
                tileWidth = shelf.tileWidth
                view.collectionViewLayout.invalidateLayout()
            }

            // A drag or drop under way owns the order until it lands; what
            // changed meanwhile is caught up on when it's over.
            guard !view.hasActiveDrag, !view.hasActiveDrop else {
                pending = true
                // Taken back to To Try: gone from here now, not once the
                // system's done with the drag, which is a good while after;
                // the shelf closes up then.
                let gone = Set(ids).subtracting(shelf.places.map(\.id))
                for id in gone {
                    guard let path = dataSource.indexPath(for: .place(id)),
                          let cell = view.cellForItem(at: path) else { continue }
                    UIView.animate(withDuration: 0.2) { cell.contentView.alpha = 0 }
                }
                return
            }
            pending = false

            let next = shelf.places.map(\.id)
            let landedChanged = landed != shelf.landed
            let totalChanged = total != shelf.total
            landed = shelf.landed
            total = shelf.total

            var snapshot = NSDiffableDataSourceSnapshot<Int, Cell>()
            snapshot.appendSections([0])
            snapshot.appendItems(next.map(Cell.place), toSection: 0)
            if shelf.full {
                snapshot.appendSections([1])
                snapshot.appendItems([.all], toSection: 1)
            }
            let current = dataSource.snapshot()
            if current.itemIdentifiers != snapshot.itemIdentifiers || current.sectionIdentifiers != snapshot.sectionIdentifiers {
                ids = next
                let motion = animated && !UIAccessibility.isReduceMotionEnabled
                dataSource.apply(snapshot, animatingDifferences: motion)
                // Each tile's VoiceOver moves name its neighbours.
                refresh()
            } else if landedChanged {
                refresh()
            }
            if totalChanged, shelf.full {
                var again = dataSource.snapshot()
                again.reconfigureItems([.all])
                dataSource.apply(again, animatingDifferences: false)
            }

            // Just kept: newest first, so bring the shelf back to show it.
            if landedChanged, let id = shelf.landed, let index = ids.firstIndex(of: id) {
                reveal(index, in: view)
            }
        }

        private func catchUp() {
            // The session is still winding down when it says it's ended.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pending, let shelf = self.shelf else { return }
                self.update(to: shelf)
            }
        }

        private func refresh() {
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(snapshot.itemIdentifiers(inSection: 0))
            dataSource.apply(snapshot, animatingDifferences: false)
        }

        private func reveal(_ index: Int, in view: UICollectionView) {
            guard let frame = view.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame else { return }
            let maxX = max(0, view.contentSize.width - view.bounds.width)
            let x = min(max(frame.minX - 20, 0), maxX)
            view.setContentOffset(CGPoint(x: x, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
        }

        private func tile(for item: Item) -> some View {
            let index = ids.firstIndex(of: item.id)
            let reorder = shelf.reorder
            let before = index.flatMap { $0 > 0 ? ids[$0 - 1] : nil }
            let after = index.flatMap { $0 + 1 < ids.count ? ids[$0 + 1] : nil }
            let open = shelf.open
            return RotationTile(
                item: item,
                landed: landed == item.id,
                open: { open(item) },
                earlier: reorder.flatMap { move in before.map { target in { withAnimation(.snappy) { move(item.id, target) } } } },
                later: reorder.flatMap { move in after.map { target in { withAnimation(.snappy) { move(item.id, target) } } } }
            )
        }

        // MARK: Layout

        func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
            let height = view.bounds.height
            return indexPath.section == 0
                ? CGSize(width: tileWidth, height: height)
                : CGSize(width: tileWidth * 0.7, height: height)
        }

        func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
            // In line with the cards; the All tile sits a tile's gap on.
            if section == 0 {
                return UIEdgeInsets(top: 0, left: 20, bottom: 0, right: dataSource.snapshot().numberOfSections > 1 ? 10 : 20)
            }
            return UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 20)
        }

        // MARK: Taps

        func collectionView(_ view: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            view.deselectItem(at: indexPath, animated: false)
            guard case .place(let id)? = dataSource.itemIdentifier(for: indexPath), let item = byID[id] else { return }
            Haptics.tap()
            shelf.open(item)
        }

        // MARK: Moving a tile

        func collectionView(_ view: UICollectionView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem] {
            guard shelf.reorder != nil, case .place(let id)? = dataSource.itemIdentifier(for: indexPath) else { return [] }
            session.localContext = Self.shelfDrag
            ShelfDrag.shared.tile = id
            let item = UIDragItem(itemProvider: NSItemProvider(object: id.uuidString as NSString))
            item.localObject = id
            return [item]
        }

        func collectionView(_ view: UICollectionView, dragSessionDidEnd session: UIDragSession) {
            ShelfDrag.shared.tile = nil
            catchUp()
        }

        func collectionView(_ view: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool {
            true
        }

        func collectionView(_ view: UICollectionView, dragPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
            cardPreview(at: indexPath, in: view)
        }

        func collectionView(_ view: UICollectionView, dropPreviewParametersForItemAt indexPath: IndexPath) -> UIDragPreviewParameters? {
            cardPreview(at: indexPath, in: view)
        }

        /// The lift is the card alone, its own rounded shape.
        private func cardPreview(at indexPath: IndexPath, in view: UICollectionView) -> UIDragPreviewParameters? {
            guard let cell = view.cellForItem(at: indexPath) else { return nil }
            let parameters = UIDragPreviewParameters()
            parameters.backgroundColor = .clear
            parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: Radius.card)
            return parameters
        }

        // MARK: Dropping

        private func fromShelf(_ session: UIDropSession) -> Bool {
            session.localDragSession?.localContext as? String == Self.shelfDrag
        }

        func collectionView(_ view: UICollectionView, canHandle session: UIDropSession) -> Bool {
            fromShelf(session) || (ShelfDrag.shared.id != nil && shelf.keep != nil)
        }

        func collectionView(_ view: UICollectionView, dropSessionDidEnd session: UIDropSession) {
            catchUp()
        }

        func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                            withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal {
            if fromShelf(session) {
                return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
            }
            guard ShelfDrag.shared.id != nil, shelf.keep != nil else {
                return UICollectionViewDropProposal(operation: .forbidden)
            }
            // Sorted by distance there's no place to choose: it just goes in.
            // A move, so the card carries no + badge: it leaves To Try.
            return UICollectionViewDropProposal(
                operation: session.allowsMoveOperation ? .move : .copy,
                intent: shelf.reorder == nil ? .unspecified : .insertAtDestinationIndexPath
            )
        }

        func collectionView(_ view: UICollectionView, performDropWith coordinator: UICollectionViewDropCoordinator) {
            // Past the places (onto All, or the shelf's end): last.
            let destination: Int = {
                guard let path = coordinator.destinationIndexPath, path.section == 0 else { return ids.count }
                return min(path.item, ids.count)
            }()

            if let drop = coordinator.items.first, let source = drop.sourceIndexPath,
               case .place(let id)? = dataSource.itemIdentifier(for: source) {
                let to = min(destination, ids.count - 1)
                guard to != source.item, let reorder = shelf.reorder else {
                    coordinator.drop(drop.dragItem, toItemAt: source)
                    return
                }
                let target = ids[to]
                var snapshot = dataSource.snapshot()
                if to > source.item {
                    snapshot.moveItem(.place(id), afterItem: .place(target))
                } else {
                    snapshot.moveItem(.place(id), beforeItem: .place(target))
                }
                ids = snapshot.itemIdentifiers(inSection: 0).compactMap { if case .place(let id) = $0 { id } else { nil } }
                dataSource.apply(snapshot, animatingDifferences: true)
                coordinator.drop(drop.dragItem, toItemAt: IndexPath(item: to, section: 0))
                reorder(id, target)
                refresh()
                return
            }

            // A place from To Try: kept, in front of the place it's let go
            // on, or after the last.
            guard let id = ShelfDrag.shared.id, let keep = shelf.keep else { return }
            ShelfDrag.shared.id = nil
            let before = destination < ids.count ? ids[destination] : nil
            let last = ids.last
            // Its tile goes in now, where the gap opened, and the card
            // settles into it: the system draws the card becoming the tile.
            if let item = shelf.resolve?(id), byID[id] == nil, let drop = coordinator.items.first {
                byID[id] = item
                var snapshot = dataSource.snapshot()
                if let before {
                    snapshot.insertItems([.place(id)], beforeItem: .place(before))
                } else {
                    snapshot.appendItems([.place(id)], toSection: 0)
                }
                ids.insert(id, at: destination)
                dataSource.apply(snapshot, animatingDifferences: true)
                coordinator.drop(drop.dragItem, toItemAt: IndexPath(item: destination, section: 0))
                pending = true
            }
            if let before {
                keep(id, before)
            } else if let last {
                keep(id, last)
                shelf.reorder?(id, last)
            } else {
                keep(id, nil)
            }
        }
    }
}
