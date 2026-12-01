import SwiftUI

/// Nothing to show: a title and a line under it, in the brand's type
/// rather than the system's grey placeholder, aligned to the cards'
/// leading edge. A glyph can sit above (a chosen filter's, or the sync
/// arrows while a joined list arrives) and actions below.
struct EmptyState<Actions: View>: View {
    let title: String
    let message: String
    var glyph: String? = nil
    @ViewBuilder var actions: () -> Actions

    init(title: String, message: String, glyph: String? = nil,
         @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }) {
        self.title = title
        self.message = message
        self.glyph = glyph
        self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let glyph {
                Image(systemName: glyph)
                    .font(.largeTitle.weight(.medium))
                    .foregroundStyle(AppBackground.tertiaryInk)
                    .frame(minHeight: 56)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.displayBold(.card))
                    .foregroundStyle(AppBackground.ink)
                    .accessibilityAddTraits(.isHeader)
                // No line under the title when there's nothing to add.
                if !message.isEmpty {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            actions()
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}
