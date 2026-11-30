import SwiftUI

// Sheets have three kinds of header, and each is drawn one way:
// - a root sheet: its title leading, the close button trailing (`sheetTitle`);
// - a page pushed inside one: back leading, a compact title centred, the
//   same close trailing (`pageTitle`, on the system toolbar);
// - a moment (the paywall, Busy day, Did you go?): a hero title centred in
//   the content (`MomentTitle`), the close button floating (`momentClose`).
// The close button is always `SheetCloseButton`, at `SheetInset.close`.

extension View {
    /// A root sheet's header: the title and the close button on one line,
    /// in the display face. Replaces the navigation bar (hidden here) so
    /// the title gets the full width — the leading toolbar slot hugs its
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
                            // The title keeps the cards' edge; the button
                            // sits a little further out, on the sheet's corner.
                            .padding(.leading, SheetInset.content - SheetInset.close)
                        SheetCloseButton(onClose: onClose)
                    }
                    .padding(.horizontal, SheetInset.close)
                    .padding(.top, SheetInset.close)
                    .padding(.bottom, 8)
                }
            }
            .overlay(alignment: .top) {
                if title == nil {
                    SheetCloseButton(onClose: onClose)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, SheetInset.close)
                        .padding(.top, SheetInset.close)
                }
            }
    }

    /// A page pushed inside a sheet: the system back button leading, the
    /// title compact and centred, and the sheet's close button trailing.
    /// The toolbar places both circles 16pt in, where `sheetTitle` puts its
    /// close button. `onClose` closes the whole sheet, not just this page.
    func pageTitle(_ title: String?, onClose: @escaping () -> Void) -> some View {
        navigationTitle(title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let title {
                    ToolbarItem(placement: .principal) {
                        Text(title)
                            .font(.displayBold(.compact))
                            .foregroundStyle(AppBackground.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                SheetCloseToolbarItem(onClose: onClose)
            }
    }

    /// A moment's close button: floating over the content, in the same
    /// spot as every other sheet's. Nil leaves the moment with no way out
    /// but its own buttons (the update screen).
    func momentClose(label: String = "Close", onClose: (() -> Void)?) -> some View {
        overlay(alignment: .topTrailing) {
            if let onClose {
                SheetCloseButton(label: label, onClose: onClose)
                    .padding(.top, SheetInset.close)
                    .padding(.trailing, SheetInset.close)
            }
        }
    }
}

/// A moment's title: big, centred, in the display face.
struct MomentTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.displayBold(.hero))
            .lineSpacing(-4)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}
