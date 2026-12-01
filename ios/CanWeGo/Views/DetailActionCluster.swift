import SwiftUI

/// The detail drawer's actions, floating bottom right: plain glass circles
/// for the side actions, and the main one in solid white — "We did go!"
/// (or "Put back") spelled out. Calendar lives in the plan, not here.
struct DetailActionCluster: View {
    let item: Item
    /// "We did go!" was tapped and the drawer is on its way out.
    let done: Bool
    let share: () -> Void
    /// Share was tapped and the link is still being made.
    var makingLink = false
    let went: () -> Void
    let putBack: () -> Void
    /// A place in rotation: another visit, in place of Put back.
    var wentAgain: (() -> Void)? = nil

    @Environment(\.openURL) private var openURL

    private var link: URL? { item.url.flatMap(URL.init(string:)) }

    private var directions: URL? { item.isPlace ? item.directionsURL : nil }

    var body: some View {
        // Directions, Share, the link and the main button can outgrow a
        // small phone at large text; Directions gives way first.
        ViewThatFits(in: .horizontal) {
            actions(showingDirections: true)
            actions(showingDirections: false)
        }
    }

    private var shareButton: some View {
        ShareCircleButton(making: makingLink, action: share)
    }

    private func actions(showingDirections: Bool) -> some View {
        FloatingActions {
            if item.isDone && !done {
                shareButton
                if let link { FloatingCircleButton("Open link", systemImage: "safari") { openURL(link) } }
                if item.inRotation, let wentAgain {
                    FloatingMainButton("We went again", systemImage: "checkmark", action: wentAgain)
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
                if item.canMarkDone || done {
                    FloatingMainButton(
                        done ? "Done" : (item.isMissed ? Voice.didGoAfterAll : Voice.didGoBang),
                        systemImage: done ? "checkmark.circle.fill" : "checkmark",
                        action: went
                    )
                    .allowsHitTesting(!done)
                }
            }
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
