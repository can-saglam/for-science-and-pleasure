import SwiftUI

/// The two answers to "Again?" after a place you've been to: ours, in
/// rotation, or once was enough. Did you go? asks it; the drawer asks in its action row.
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
