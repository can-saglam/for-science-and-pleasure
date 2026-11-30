import SwiftUI

/// The display sizes. Each is tied to one text style, so it grows with
/// Dynamic Type in step with the system text around it.
enum DisplaySize {
    /// First-run headlines, the paywall, the capture prompt.
    case hero
    /// A sheet's or drawer's title.
    case sheet
    /// Figures on a pass: saved, been, since.
    case stat
    /// A card's title in the list.
    case card
    /// A Settings sub-page's title in its bar.
    case compact
    /// A compact card's title.
    case small

    var size: CGFloat {
        switch self {
        case .hero: 40
        case .sheet: 30
        case .stat: 24
        case .card: 22
        case .compact: 20
        case .small: 18
        }
    }

    var style: Font.TextStyle {
        switch self {
        case .hero: .largeTitle
        case .sheet: .title2
        case .stat: .title3
        case .card: .body
        case .compact: .headline
        case .small: .subheadline
        }
    }
}

/// The display face, PP Neue Gstaad, for titles; everything else is on
/// the system font. Both cuts are the Condensed ones: they keep two-line
/// titles short, and at card sizes the Regular reads as normal width.
extension Font {
    /// Card titles, in the Condensed Regular cut.
    static func display(_ size: DisplaySize) -> Font {
        .custom("PPNeueGstaad-CondensedRegular", size: size.size, relativeTo: size.style)
    }

    /// Headlines and titles, in the Condensed Bold cut.
    static func displayBold(_ size: DisplaySize) -> Font {
        .custom("PPNeueGstaad-CondensedBold", size: size.size, relativeTo: size.style)
    }

    /// Off the scale, for type sized by its frame (an avatar's initial)
    /// or set by a frame that isn't text (the pass). Prefer the scale.
    static func displayBold(size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom("PPNeueGstaad-CondensedBold", size: size, relativeTo: style)
    }
}

