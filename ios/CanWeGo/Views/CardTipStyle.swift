import SwiftUI
import TipKit

/// A tip dressed as a card in the list it sits in: the card's radius,
/// lift, hairline and padding, the display face for its title, so it reads
/// as part of the list rather than a system banner dropped on top of it.
struct CardTipStyle: TipViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let image = configuration.image {
                image
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppBackground.ink)
                    .frame(width: 34, height: 34)
                    .background(AppBackground.ink.opacity(0.07), in: .circle)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 3) {
                configuration.title
                    .font(.display(.small))
                    .foregroundStyle(AppBackground.ink)
                if let message = configuration.message {
                    message
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !configuration.actions.isEmpty {
                    HStack(spacing: 16) {
                        ForEach(configuration.actions) { action in
                            Button(action: action.handler) { action.label() }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppBackground.ink)
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.top, configuration.image == nil ? 0 : 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)

            Button {
                configuration.tip.invalidate(reason: .tipClosed)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppBackground.secondaryInk)
                    .frame(width: 26, height: 26)
                    .background(AppBackground.ink.opacity(0.06), in: .circle)
                    // A full-size target around the small mark, pulled back
                    // into the corner so it doesn't push the text in.
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.top, -6)
            .padding(.trailing, -10)
            .padding(.bottom, -10)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(ItemCard.plainBackground, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(AppBackground.hairline, lineWidth: 1)
        )
    }
}

extension View {
    /// TipKit's own panel stays out of the way so only the card shows.
    func cardTip() -> some View {
        self
            .tipViewStyle(CardTipStyle())
            .tipBackground(Color.clear)
            .tipCornerRadius(Radius.card)
    }
}
