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
    @State private var drag = ShelfDrag.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The tile being moved by hand, how far the finger has gone, and how
    /// much of that the tile has already taken up by changing places.
    @State private var moving: UUID?
    @State private var travel: CGFloat = 0
    @State private var taken: CGFloat = 0
    /// Set as a move ends, so the tile's button doesn't open on release.
    @State private var justMoved = false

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

    /// Hold a tile, then slide it: past half a tile it swaps with its
    /// neighbour, and stays under the finger while the others make way.
    /// `x` is how far the finger has gone since the hold, nil once let go.
    private func moved(_ item: Item, in shown: [Item], by x: CGFloat?) {
        guard let x else {
            withAnimation(.snappy) {
                moving = nil
                travel = 0
                taken = 0
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                justMoved = false
            }
            return
        }
        guard let reorder else { return }
        if moving != item.id {
            justMoved = true
            Haptics.selection()
            moving = item.id
            taken = 0
        }
        travel = x
        let step = TileSize.width(typeSize) + 10
        guard let now = shown.firstIndex(where: { $0.id == item.id }) else { return }
        let over = travel - taken
        if over > step / 2, now + 1 < shown.count {
            withAnimation(.snappy) {
                reorder(item.id, shown[now + 1].id)
                taken += step
            }
        } else if over < -step / 2, now > 0 {
            withAnimation(.snappy) {
                reorder(item.id, shown[now - 1].id)
                taken -= step
            }
        }
    }

    private var shelf: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    let shownPlaces = Array(places.prefix(Self.shown))
                    ForEach(Array(shownPlaces.enumerated()), id: \.element.id) { index, item in
                        let isMoving = moving == item.id
                        RotationTile(item: item, landed: undoBin.landed == item.id) {
                            // Let go after a move: not a tap.
                            if !justMoved { open(item) }
                        }
                            .id(item.id)
                            .scaleEffect(isMoving ? 1.06 : 1)
                            .shadow(color: .black.opacity(isMoving ? 0.18 : 0), radius: 12, y: 6)
                            .offset(x: isMoving ? travel - taken : 0)
                            .zIndex(isMoving ? 1 : 0)
                            .animation(.snappy, value: isMoving)
                            .gesture(HoldToMove(isEnabled: reorder != nil) { x in
                                moved(item, in: shownPlaces, by: x)
                            })
                            .modifier(Reorderable(
                                item: item,
                                before: index > 0 ? shownPlaces[index - 1].id : nil,
                                after: index + 1 < shownPlaces.count ? shownPlaces[index + 1].id : nil,
                                reorder: reorder,
                                keep: keep
                            ))
                    }
                    if full {
                        AllTile(count: places.count, action: showAll)
                    }
                }
            }
            // Margins, not padding: scrolling to a tile then stops
            // in line with the cards, not at the screen's edge.
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .scrollDisabled(moving != nil)
            // Let go past the tiles: a place from To Try goes in first.
            .onDrop(of: [.text], delegate: ShelfDrop(target: nil, reorder: nil, keep: keep))
            // Just kept: newest first, so it's the first tile. Bring
            // the shelf back to its start to show it arrive.
            .onChange(of: undoBin.landed) { _, id in
                guard let id, places.prefix(Self.shown).contains(where: { $0.id == id }) else { return }
                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .leading) }
            }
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

/// Where a place from To Try can be let go, and, for VoiceOver, the
/// shelf's long-press move as two actions.
private struct Reorderable: ViewModifier {
    let item: Item
    let before: UUID?
    let after: UUID?
    let reorder: ((UUID, UUID) -> Void)?
    let keep: ((UUID, UUID?) -> Void)?

    func body(content: Content) -> some View {
        if let reorder {
            content
                .onDrop(of: [.text], delegate: ShelfDrop(target: item.id, reorder: reorder, keep: keep))
                .accessibilityActions {
                    if let before {
                        Button("Move earlier") { withAnimation(.snappy) { reorder(item.id, before) } }
                    }
                    if let after {
                        Button("Move later") { withAnimation(.snappy) { reorder(item.id, after) } }
                    }
                }
        } else {
            content
                .onDrop(of: [.text], delegate: ShelfDrop(target: item.id, reorder: nil, keep: keep))
        }
    }
}

/// A tile, or the shelf past them, as somewhere to drop. A tile being
/// moved takes the place of the one it passes over; a place from To Try
/// is kept where it's let go.
private struct ShelfDrop: DropDelegate {
    let target: UUID?
    let reorder: ((UUID, UUID) -> Void)?
    let keep: ((UUID, UUID?) -> Void)?

    private var dragged: UUID? { ShelfDrag.shared.id }

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }

    func dropEntered(info: DropInfo) {
        guard let dragged, let target, dragged != target, let reorder else { return }
        reorder(dragged, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        guard let dragged else { return false }
        keep?(dragged, target)
        ShelfDrag.shared.id = nil
        return true
    }
}

/// UIKit's long press, which leaves a swipe to the scroll view and, once
/// it holds, follows the finger. A SwiftUI drag there stops the shelf
/// scrolling.
private struct HoldToMove: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    /// How far across the screen the finger has gone since the hold; nil
    /// when it lifts.
    let changed: (CGFloat?) -> Void

    final class Coordinator { var start: CGFloat = 0 }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.3
        return hold
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let x = recognizer.location(in: nil).x
        switch recognizer.state {
        case .began:
            context.coordinator.start = x
            changed(0)
        case .changed:
            changed(x - context.coordinator.start)
        default:
            changed(nil)
        }
    }
}

/// The tile size, shared so the All tile lines up with the places.
private enum TileSize {
    static let height: CGFloat = 164
    static func width(_ type: DynamicTypeSize) -> CGFloat { type.isAccessibilitySize ? 220 : 136 }
}

private struct RotationTile: View {
    let item: Item
    var landed = false
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var landings = 0

    private var width: CGFloat { TileSize.width(typeSize) }

    /// Where it is, else what it is.
    private var detail: String? {
        [item.area, item.category.map(Item.categoryLabel)].compactMap { $0?.isEmpty == false ? $0 : nil }.first
    }

    var body: some View {
        card
        .onTapGesture {
            Haptics.tap()
            open()
        }
        .modifier(LandingLift(trigger: landings))
        .onAppear { if landed && landings == 0 { landings += 1 } }
        .onChange(of: landed) { _, now in if now { landings += 1 } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
        .accessibilityActions {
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
