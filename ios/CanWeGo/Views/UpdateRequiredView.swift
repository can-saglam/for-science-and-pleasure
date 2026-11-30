import SwiftUI

/// The kill switch's face. Shown full-screen, undismissable, when the server's
/// `min_build` is above this build: the library underneath is frozen and no
/// sync runs until the app is updated. Calm rather than alarming — the user
/// did nothing wrong, their app is just behind.
struct UpdateRequiredView: View {
    @State private var syncStatus = SyncStatus.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            ThemeFill(color: AppBackground.base)

            VStack(spacing: 0) {
                Spacer()

                LogoTitle(height: 34)
                    .padding(.bottom, 36)

                Image(systemName: "arrow.down.circle")
                    .font(.largeTitle.weight(.light))
                    .imageScale(.large)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .padding(.bottom, 20)

                // A moment: the hero title, centred. Undismissable, so no
                // close button; updating is the only way on.
                MomentTitle("Time for an update")
                    .foregroundStyle(AppBackground.ink)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 10)

                Text("This version of Can We Go? can\u{2019}t keep your list in step any more. Update to carry on where you left off. Nothing you\u{2019}ve saved is lost.")
                    .font(.subheadline)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)

                Spacer()

                if let url = syncStatus.storeURL {
                    PrimaryButton("Update") { openURL(url) }
                        .padding(.horizontal, 28)
                    .padding(.bottom, 10)
                }

                Text("Build \(SupabaseSync.buildNumber)")
                    .font(.caption2)
                    .foregroundStyle(AppBackground.tertiaryInk)
                    .padding(.bottom, 8)
            }
        }
        .appColorScheme()
        .interactiveDismissDisabled()
    }
}
