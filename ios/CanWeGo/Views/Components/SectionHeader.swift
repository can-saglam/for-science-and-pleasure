import SwiftUI

/// A section's name over a run of cards or rows: quiet, sentence case,
/// with how many there are or a value at the trailing end. The list's
/// sections, Settings' and the theme row all use it.
struct SectionHeader: View {
    let title: String
    var count: Int? = nil
    /// A value at the trailing end: the theme in use.
    var detail: String? = nil
    /// The card lists' headers sit a little in from the cards' edge and
    /// clear of the card above. A List's section header and the theme row
    /// are already placed by what holds them.
    var spaced = true

    // Title and count on the theme's own ink levels, not the system
    // `.secondary` / `.tertiary` pair: those resolve to a different grey
    // per theme, so the count sometimes came out *brighter* than its
    // title, or on the darker themes all but vanished.

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .foregroundStyle(AppBackground.secondaryInk)
            if let count {
                // Rolls 3 → 2 as a card leaves, instead of flickering.
                Text("\(count)")
                    .foregroundStyle(AppBackground.tertiaryInk)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: count)
            }
            if let detail {
                Spacer(minLength: 8)
                Text(detail)
                    .fontWeight(.regular)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: detail)
            }
        }
        .font(.footnote.weight(.semibold))
        .textCase(nil)
        .padding(.leading, spaced ? 4 : 0)
        .padding(.top, spaced ? 12 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        // So the headings rotor jumps section to section.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
