import SwiftData
import SwiftUI

/// The two answers to "Again?" after a place you've been to: ours, in
/// rotation, or once was enough. Shared by the sheet and Did you go?.
struct AgainChoices: View {
    let keep: () -> Void
    let once: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button {
                Haptics.success()
                keep()
            } label: {
                Label("Keep it in rotation", systemImage: "arrow.trianglehead.2.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppBackground.onProminent)
                    .frame(maxWidth: .infinity)
            }
            .prominentGlass()

            Button {
                Haptics.tap()
                once()
            } label: {
                Label("Once was enough", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppBackground.ink)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .controlSize(.large)
    }
}

/// Asked once, right after "We did go" on a place. Closing it answers
/// nothing: the place is just somewhere you've been, and its menu can
/// still put it in rotation later.
struct AgainSheet: View {
    let item: Item

    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            AgainChoices(
                keep: { item.keepInRotation(); dismiss() },
                once: { item.onceWasEnough(); dismiss() }
            )
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .momentClose { dismiss() }
        .background { ThemeFill(color: AppBackground.sheet) }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppBackground.sheet)
    }

    /// Laid out like Did you go?: the photo with the question on its foot,
    /// or the place's colour washing in when there's none.
    @ViewBuilder
    private var heading: some View {
        let text = VStack(alignment: .leading, spacing: 8) {
            Text("Again?")
                .font(.displayBold(.sheet))
            Text(item.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppBackground.secondaryInk)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)

        if let url = item.imageUrl.flatMap(URL.init(string:)) {
            HeroPhoto(url: url, placeholder: item.accentColor, height: 190)
                .accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) {
                    text.padding(.horizontal, 20).padding(.bottom, 6)
                }
        } else {
            text
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 40)
                .background(alignment: .top) {
                    LinearGradient(
                        colors: [item.accentColor.opacity(0.22), item.accentColor.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 200)
                }
        }
    }
}
