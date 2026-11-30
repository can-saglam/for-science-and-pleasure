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

extension View {
    /// A drawer's header: the title and the close button on one line, in
    /// the display face. Replaces the navigation bar (hidden here) so the
    /// title gets the full width — the leading toolbar slot hugs its
    /// capsule and was clipping "Where are we going?" to "W…".
    ///
    /// A nil title is for content that runs edge to edge under the header
    /// (the capture drawer's photo): the close button floats in the same
    /// spot with no inset.
    func sheetTitle(_ title: String?, onClose: @escaping () -> Void) -> some View {
        toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let title {
                    HStack(alignment: .top, spacing: 12) {
                        Text(title)
                            .font(.displayBold(.sheet))
                            .foregroundStyle(AppBackground.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                            // Sits on the button's optical centre line.
                            .padding(.top, 7)
                        SheetCloseButton(onClose: onClose)
                    }
                    .padding(.horizontal, 20)
                    // Clears the sheet's drag indicator with room to breathe.
                    .padding(.top, 30)
                    .padding(.bottom, 8)
                }
            }
            .overlay(alignment: .top) {
                if title == nil {
                    SheetCloseButton(onClose: onClose)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 20)
                        .padding(.top, 30)
                }
            }
    }
}

private struct SheetCloseButton: View {
    let onClose: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onClose()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(AppBackground.ink)
                // Same 44pt circle the toolbar used to draw.
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Close")
    }
}
