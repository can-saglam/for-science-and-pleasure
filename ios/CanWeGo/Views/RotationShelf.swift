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

    static let shown = 10
    /// The shelf's row in the list, for scrolling a landing into view.
    static let row = "rotation-shelf"

    @State private var undoBin = UndoBin.shared
    /// Folded or not, kept between launches: the shelf is the first thing
    /// on Places, and someone who folds it wants it to stay out of the way.
    @AppStorage("rotationShelfOpen") private var isOpen = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var full: Bool { places.count > Self.shown }

    private func toggle() {
        Haptics.tap()
        if reduceMotion {
            isOpen.toggle()
        } else {
            withAnimation(.snappy) { isOpen.toggle() }
        }
    }

    var body: some View {
        // The same gap under the heading as To Try leaves above its cards.
        VStack(alignment: .leading, spacing: 18) {
            heading
            if isOpen {
                shelf
                    .transition(.opacity)
            }
        }
        // Kept while folded: open it, so the landing is seen.
        .onChange(of: undoBin.landed) { _, id in
            guard let id, !isOpen, places.contains(where: { $0.id == id }) else { return }
            withAnimation(reduceMotion ? nil : .snappy) { isOpen = true }
        }
    }

    /// The line folds the shelf, as Archive's does, chevron on the right.
    /// All sits just before it, on the same line, so the shelf doesn't
    /// move when it fills up.
    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Button(action: toggle) {
                // In line with the cards; the header adds its own 4.
                SectionHeader(title: "In rotation", count: places.count)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Collapse" : "Expand")

            if full && isOpen {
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
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .padding(14)
                    .contentShape(.rect)
                    .padding(-14)
            }
            .buttonStyle(.plain)
            // The title already folds it for VoiceOver.
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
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
                keep: keep
            )
        }
    }
}

/// What's being dragged toward the shelf: a tile, or a place from To
/// Try. Cleared when the drag ends, however it ends.
@Observable
final class ShelfDrag {
    static let shared = ShelfDrag()
    var id: UUID?

    /// The drag's payload, which clears `id` when the system lets go of
    /// it: dropped, cancelled, or let go anywhere.
    func start(_ id: UUID) -> NSItemProvider {
        self.id = id
        let token = DragToken(object: id.uuidString as NSString)
        token.onEnd = { [weak self] in
            DispatchQueue.main.async { if self?.id == id { self?.id = nil } }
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

        func attach(_ view: UICollectionView, to shelf: ShelfCollection) {
            self.view = view
            view.delegate = self
            view.dragDelegate = self
            view.dropDelegate = self

            let place = UICollectionView.CellRegistration<UICollectionViewCell, UUID> { [unowned self] cell, _, id in
                cell.backgroundConfiguration = .clear()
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

            let next = shelf.places.map(\.id)
            let landedChanged = landed != shelf.landed
            let totalChanged = total != shelf.total
            landed = shelf.landed
            total = shelf.total

            // A drag or drop under way owns the order until it lands.
            guard !view.hasActiveDrag, !view.hasActiveDrop else { return }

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
            let item = UIDragItem(itemProvider: NSItemProvider(object: id.uuidString as NSString))
            item.localObject = id
            return [item]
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

        func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: UIDropSession,
                            withDestinationIndexPath destination: IndexPath?) -> UICollectionViewDropProposal {
            if fromShelf(session) {
                return UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
            }
            guard ShelfDrag.shared.id != nil, shelf.keep != nil else {
                return UICollectionViewDropProposal(operation: .forbidden)
            }
            // Sorted by distance there's no place to choose: it just goes in.
            return UICollectionViewDropProposal(
                operation: .copy,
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
            if destination < ids.count {
                keep(id, ids[destination])
            } else if let last = ids.last {
                keep(id, last)
                shelf.reorder?(id, last)
            } else {
                keep(id, nil)
            }
        }
    }
}
