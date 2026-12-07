import SwiftUI

/// The detail drawer's actions, floating bottom right: plain glass circles
/// for the side actions, and the main one in solid white — "We did go!"
/// (or "Put back") spelled out. Calendar lives in the plan, not here.
///
/// A place you've been to offers Keep in rotation in the main button's
/// place (We did go! turns into Done, then into it), and a place in
/// rotation says so there instead — tap it to take it off the shelf.
struct DetailActionCluster: View {
    let item: Item
    /// "We did go!" was tapped and is showing Done: an event's drawer is on
    /// its way out, a place's row is about to settle.
    let done: Bool
    let share: () -> Void
    /// Share was tapped and the link is still being made.
    var makingLink = false
    let went: () -> Void
    let putBack: () -> Void
    var keep: () -> Void = {}
    var takeOut: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @Namespace private var glass

    private var link: URL? { item.url.flatMap(URL.init(string:)) }

    private var directions: URL? { item.isPlace ? item.directionsURL : nil }

    var body: some View {
        // Directions, Share, the link and the main button can outgrow a
        // small phone at large text: Keep in rotation shortens to Keep
        // first, then Directions gives way.
        ViewThatFits(in: .horizontal) {
            actions(showingDirections: true)
            actions(showingDirections: true, shortKeep: true)
            actions(showingDirections: false)
        }
    }

    private var shareButton: some View {
        ShareCircleButton(making: makingLink, action: share)
    }

    private func actions(showingDirections: Bool, shortKeep: Bool = false) -> some View {
        FloatingActions {
            if item.isDone && !done {
                // A place keeps Directions, so the row doesn't jump when
                // Done becomes Keep in rotation.
                if item.isPlace, showingDirections || link == nil, let directions {
                    FloatingCircleButton("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") { openURL(directions) }
                }
                shareButton
                if let link { FloatingCircleButton("Open link", systemImage: "safari") { openURL(link) } }
                if item.isPlace {
                    rotationButton(short: shortKeep)
                } else if item.canPutBack {
                    FloatingMainButton("Put back", systemImage: "arrow.uturn.backward", action: putBack)
                }
            } else {
                if showingDirections || link == nil, let directions {
                    FloatingCircleButton("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") { openURL(directions) }
                }
                shareButton
                if let link {
                    FloatingCircleButton("Open link", systemImage: "safari") { openURL(link) }
                }
                if item.inRotation && !done {
                    rotationButton(short: shortKeep)
                } else if item.canMarkDone || done {
                    FloatingMainButton(
                        done ? "Done" : (item.isMissed ? Voice.didGoAfterAll : Voice.didGoBang),
                        systemImage: done ? "checkmark.circle.fill" : "checkmark",
                        action: went
                    )
                    .glassEffectID("main", in: glass)
                    .allowsHitTesting(!done)
                }
            }
        }
    }

    /// In rotation, tap to take it out; been and not, Keep in rotation.
    @ViewBuilder
    private func rotationButton(short: Bool) -> some View {
        if item.inRotation {
            FloatingPillButton("In rotation", systemImage: "arrow.trianglehead.2.clockwise") {
                Haptics.tap()
                takeOut()
            }
            .accessibilityValue("On the shelf")
            .accessibilityHint("Takes it out of rotation")
            .glassEffectID("main", in: glass)
        } else {
            FloatingMainButton(short ? "Keep" : "Keep in rotation", systemImage: "arrow.trianglehead.2.clockwise", action: keep)
                .accessibilityLabel("Keep in rotation")
                .glassEffectID("main", in: glass)
        }
    }
}

/// Share, as a glass circle like its neighbours, that spins in place while
/// the link is made rather than sitting there looking dead.
private struct ShareCircleButton: View {
    let making: Bool
    let action: () -> Void
    @Environment(\.floatingRowMatch) private var match
    private var side: CGFloat { match?.height ?? 54 }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            ZStack {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 19, weight: .semibold))
                    // The symbol's arrow sits high; this centres its weight.
                    .offset(y: -1)
                    .opacity(making ? 0 : 1)
                if making {
                    ProgressView()
                        .tint(AppBackground.ink)
                }
            }
            .frame(width: side, height: side)
            .contentShape(.circle)
            .animation(.easeOut(duration: 0.2), value: making)
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppBackground.ink)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Share with a friend")
        .accessibilityValue(making ? "Making a link" : "")
    }
}
