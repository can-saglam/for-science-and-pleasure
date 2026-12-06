import SwiftUI

/// The detail drawer's actions, floating bottom right: plain glass circles
/// for the side actions, and the main one in solid white — "We did go!"
/// (or "Put back") spelled out. Calendar lives in the plan, not here.
///
/// A place asks "Again?" in this row rather than in a sheet of its own:
/// We did go! (or Go again? once you've been) turns the row into the
/// question and its two answers, and a place in rotation says so where
/// the main button would be — tap it to take the place off the shelf.
struct DetailActionCluster: View {
    let item: Item
    /// "We did go!" was tapped and the drawer is on its way out.
    let done: Bool
    let share: () -> Void
    /// Share was tapped and the link is still being made.
    var makingLink = false
    let went: () -> Void
    let putBack: () -> Void
    /// The row is asking "Again?" about this place.
    var asking = false
    /// Go again? on a place you've been to.
    var ask: () -> Void = {}
    /// The answer to Again?: true keeps it in rotation.
    var answer: (Bool) -> Void = { _ in }
    var takeOut: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @Namespace private var glass

    private var link: URL? { item.url.flatMap(URL.init(string:)) }

    private var directions: URL? { item.isPlace ? item.directionsURL : nil }

    var body: some View {
        // Directions, Share, the link and the main button can outgrow a
        // small phone at large text; Directions gives way first. Asking,
        // the question goes before the answers do.
        Group {
            if asking && !done {
                ViewThatFits(in: .horizontal) {
                    question(showingWords: true)
                    question(showingWords: false)
                }
                .transition(.blurReplace)
            } else {
                ViewThatFits(in: .horizontal) {
                    actions(showingDirections: true)
                    actions(showingDirections: false)
                }
                .transition(.blurReplace)
            }
        }
        .animation(.snappy, value: asking)
    }

    private var shareButton: some View {
        ShareCircleButton(making: makingLink, action: share)
    }

    private func question(showingWords: Bool) -> some View {
        FloatingActions {
            if showingWords {
                Text("Again?")
                    .font(.headline)
                    .foregroundStyle(AppBackground.ink)
                    .lineLimit(1)
                    // No glass of its own (it isn't a button), so a halo
                    // in the sheet's colour keeps it clear of the text
                    // scrolling underneath.
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule()
                            .fill(AppBackground.sheet)
                            .blur(radius: 8)
                    }
                    .accessibilityAddTraits(.isHeader)
            }
            FloatingPillButton("Once", systemImage: nil) { answer(false) }
            .accessibilityLabel("Once was enough")
            FloatingMainButton("Keep in rotation", systemImage: nil) { answer(true) }
            .glassEffectID("main", in: glass)
        }
    }

    private func actions(showingDirections: Bool) -> some View {
        FloatingActions {
            if item.isDone && !done {
                shareButton
                if let link { FloatingCircleButton("Open link", systemImage: "safari") { openURL(link) } }
                if item.isPlace {
                    rotationButton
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
                    rotationButton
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

    /// In rotation, tap to take it out; been and not, Go again?.
    @ViewBuilder
    private var rotationButton: some View {
        if item.inRotation {
            FloatingPillButton("In rotation", systemImage: "arrow.trianglehead.2.clockwise") {
                Haptics.tap()
                takeOut()
            }
            .accessibilityValue("On the shelf")
            .accessibilityHint("Takes it out of rotation")
            .glassEffectID("main", in: glass)
        } else {
            FloatingPillButton("Go again?", systemImage: "arrow.trianglehead.2.clockwise", action: ask)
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
