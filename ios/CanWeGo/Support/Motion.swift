import SwiftUI

/// The app's three springs, named for what they move, so the same kind of
/// motion feels the same everywhere. `.snappy` stays for taps that should
/// feel like the system's own. Curves are moved onto these as screens are
/// touched, not all at once.
enum Motion {
    /// Taps, chips and toggles: quick, with barely a bounce.
    static let quick = Animation.spring(duration: 0.35, bounce: 0.1)
    /// Cards landing, toasts, faces, and anything dragged springing home.
    static let settle = Animation.spring(duration: 0.55, bounce: 0.2)
    /// Pages, the onboarding deck and other big moves: long and unbouncy.
    static let glide = Animation.spring(duration: 0.9, bounce: 0)

    /// The cross-fade every window takes on a theme switch. Anything that
    /// waits for the fade to finish counts from this.
    static let themeFade: TimeInterval = 0.35
    /// A pick in The look: the new theme opens in a circle from the tile
    /// tapped until it covers the screen.
    static let themeReveal: TimeInterval = 0.6

    /// A save or a "went" landing: the button's label fades to its done
    /// state, holds long enough to read, then the sheet leaves.
    static let confirm = Animation.easeInOut(duration: 0.25)
    static let confirmHold: Duration = .seconds(0.6)
}

extension Animation {
    /// This animation, or a short fade with Reduce Motion on, which shows
    /// the end state without the travel.
    func reduced(_ reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.25) : self
    }
}
