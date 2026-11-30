import SwiftUI

// The journal's own header, not a `SectionHeader`: the year is the
// biggest thing on the page there, so it takes the display face, and the
// whole line folds the year open and shut.

/// "2025  31 things": a year of the journal, tapped to open or fold it.
struct JournalYearHeader: View {
    let year: Int
    let count: String
    let open: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: String(year))
                    .font(.displayBold(.card))
                    .foregroundStyle(AppBackground.ink)
                Text(count)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.tertiaryInk)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBackground.secondaryInk)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .animation(reduceMotion ? nil : Motion.quick, value: open)
            }
            .padding(.horizontal, 4)
            .padding(.top, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel("\(year), \(count)")
        .accessibilityHint(open ? "Collapse" : "Expand")
        .accessibilityAddTraits(.isHeader)
    }
}
