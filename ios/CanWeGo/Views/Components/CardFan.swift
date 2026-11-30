import SwiftUI

/// Saves dealt into a loose stack, back to front: each card behind shows
/// only its title line above the next, and the front one sits straight
/// and whole. Real `ItemCard`s, so the look is exactly the list's. The
/// paywall, Busy day and the first run's "There it is." and "You're in."
/// pages all deal this one fan.
///
/// `liftable` lets each card be picked up and pulled about; it springs
/// back to its seat. Cards in `reading` shimmer until their page is in.
/// `sways` sets the cards behind drifting a little, slowly, for as long
/// as the fan is up.
struct CardFan: View {
    /// Back to front; the fan shows the last four.
    let cards: [Item]
    let dealt: Bool
    var reading: Set<UUID> = []
    var liftable = false
    var sways = false

    var body: some View {
        FanStack(cards: cards, dealt: dealt, reading: reading, liftable: liftable, sways: sways)
            // The fan is a picture of the list, not something to read (its
            // callers hide it or read the titles out): past the largest
            // non-accessibility size the titles would wrap and slide under
            // the card in front. Capped outside the stack, so its scaled
            // peek follows the capped size too.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private struct FanStack: View {
    let cards: [Item]
    let dealt: Bool
    var reading: Set<UUID> = []
    var liftable = false
    var sways = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var themes = ThemeStore.shared
    /// The front card's measured height: the fan is as tall as it plus
    /// the title lines above it.
    @State private var frontHeight: CGFloat = 100
    /// How much of each card behind shows above the next: its title line
    /// and the room over it, growing with the text.
    @ScaledMetric(relativeTo: .body) private var peek: CGFloat = 42
    /// How far a held card has been pulled from its seat, and which one is
    /// up off the table.
    @State private var pulled: [UUID: CGSize] = [:]
    @State private var lifted: UUID?
    @State private var drift = false

    var body: some View {
        let shown = Array(cards.suffix(CardFan.seats.count))
        let seats = Array(CardFan.seats.suffix(shown.count))
        ZStack(alignment: .top) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                card(item, index: index, front: index == shown.count - 1, seat: seats[index], top: CGFloat(index) * peek)
            }
        }
        .frame(width: CardFan.width, height: CGFloat(max(shown.count - 1, 0)) * peek + frontHeight, alignment: .top)
        .onAppear {
            guard sways, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) { drift = true }
        }
    }

    private func card(_ item: Item, index: Int, front: Bool, seat: (tilt: Double, x: Double), top: CGFloat) -> some View {
        let sway = !sways || front ? 0.0 : (index.isMultiple(of: 2) ? 1.0 : -1.0)
        let pull = pulled[item.id] ?? .zero
        let held = lifted == item.id
        // Under Reduce Motion a card fades in where it sits; otherwise it
        // rises into its seat from below.
        let travel = !reduceMotion
        return ItemCard(item: item, oneLineTitle: !front, awayHint: false)
            .overlay {
                if reading.contains(item.id) {
                    Shimmer(highlight: .white.opacity(themes.current.isLight ? 0.55 : 0.14))
                        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: reading.contains(item.id))
            .frame(width: CardFan.width)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                // The fan's height follows the front card's, and moved a
                // third of a point it can snap the other way: a loop that
                // never draws a frame. Real changes are bigger.
                if front, abs(frontHeight - height) >= 1 { frontHeight = height }
            }
            .allowsHitTesting(liftable)
            // A held card tilts with the pull, like a card on a table
            // dragged from one edge.
            .rotationEffect(.degrees((dealt || !travel ? seat.tilt + (drift ? 1.2 : -1.2) * sway : 0) + pull.width / 16))
            .offset(
                x: (dealt || !travel ? seat.x : 0) + pull.width,
                y: top + (dealt || !travel ? (drift ? -3 : 3) * sway : 110) + pull.height
            )
            .scaleEffect(dealt || !travel ? (held ? 1.03 : 1) : 0.86)
            .opacity(dealt ? 1 : 0)
            .shadow(
                color: .black.opacity(themes.current.isLight ? (held ? 0.16 : 0.10) : (held ? 0.5 : 0.35)),
                radius: held ? 24 : 16, y: held ? 14 : 8
            )
            // Depth is fixed: a card pulled out from the middle of the
            // stack stays in the middle of the stack.
            .zIndex(Double(index))
            .animation(Motion.settle.reduced(reduceMotion).delay(reduceMotion ? 0 : Double(index) * CardFan.stagger), value: dealt)
            .animation(Motion.quick.reduced(reduceMotion), value: held)
            // Ahead of a page's scroll view, which has nothing to scroll
            // here but would still claim a vertical pull.
            .highPriorityGesture(lift(item.id), isEnabled: liftable)
    }

    private func lift(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if lifted != id {
                    lifted = id
                    Haptics.tap()
                }
                pulled[id] = value.translation
            }
            .onEnded { value in
                // Springs home, overshooting a touch, and lands with a soft
                // thud sized to how far it had to travel.
                let distance = hypot(value.translation.width, value.translation.height)
                withAnimation(Motion.settle.reduced(reduceMotion)) {
                    pulled[id] = .zero
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(reduceMotion ? 0.25 : 0.3))
                    if pulled[id] == .zero {
                        Haptics.settle(0.4 + min(distance / 200, 0.6))
                        if lifted == id { lifted = nil }
                    }
                }
            }
    }
}

extension CardFan {
    /// One width wherever it's dealt: wide enough for a two-line title,
    /// narrow enough that the cascade's shifts stay on an SE's screen.
    static let width: CGFloat = 300
    /// A beat between cards as they're dealt, back to front.
    static let stagger = 0.12
    /// The seats, back to front: (tilt°, x). A cascade rather than a
    /// spread, tilted only a little so no title dips under the next card.
    static let seats: [(tilt: Double, x: Double)] = [(-2, -15), (1.5, 13), (-1, -11), (0, 6)]
}
