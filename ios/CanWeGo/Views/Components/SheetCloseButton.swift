import SwiftUI

/// Where a sheet's buttons sit. The system's own toolbar puts its glass
/// circles 16pt in from a sheet's top and trailing edges, and the sheets
/// that keep a toolbar (Settings, with its back button, and the detail
/// drawer's menu) can't move them; every drawn close button takes the
/// same 16 so they all land in one spot. Equal on both sides, the circle
/// sits concentric with the sheet's corner.
enum SheetInset {
    static let close: CGFloat = 16
    /// A root sheet's title and content start here, on the cards' edge.
    static let content: CGFloat = 20
}

/// The xmark every sheet closes with: semibold, in the ink.
struct SheetCloseGlyph: View {
    var body: some View {
        Image(systemName: "xmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(AppBackground.ink)
    }
}

/// The one close button: a 44pt glass circle with the xmark. Sheets that
/// draw their own header place it with `sheetTitle` or `momentClose`;
/// sheets with a system toolbar use `SheetCloseToolbarItem`, which draws
/// the same glyph in the toolbar's own circle at the same spot.
struct SheetCloseButton: View {
    var label = "Close"
    let onClose: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onClose()
        } label: {
            SheetCloseGlyph()
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }
}

/// The close button for a sheet that keeps the system toolbar. The
/// toolbar draws its own 44pt glass circle, matching the back button or
/// menu beside it; the glyph is ours.
struct SheetCloseToolbarItem: ToolbarContent {
    let onClose: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Haptics.tap()
                onClose()
            } label: {
                SheetCloseGlyph()
            }
            .accessibilityLabel("Close")
        }
    }
}
