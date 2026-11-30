import SwiftUI

/// Thumbnail pulled from the source page (og:image) — shown on the share
/// preview, the capture preview, and the detail sheet. Collapses to nothing
/// if the image can't be loaded, so layouts never show a broken frame.
struct ItemImage: View {
    let url: URL
    var height: CGFloat = 170

    var body: some View {
        CachedImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                            .strokeBorder(AppBackground.ink.opacity(0.10), lineWidth: 1)
                    )
            case .failure:
                EmptyView()
            default:
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(AppBackground.wash(0.05))
                    .frame(height: height)
                    .overlay(ProgressView().tint(AppBackground.ink.opacity(0.5)))
            }
        }
    }
}
