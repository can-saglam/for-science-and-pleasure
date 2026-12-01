import AuthenticationServices
import SwiftUI

/// The front door. Sign in with Apple creates a library or opens the one
/// already on that Apple ID. Shown once — the session persists and
/// refreshes itself from then on.
struct AuthView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var errorMessage: String?
    private var auth: SupabaseAuth { SupabaseAuth.shared }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 18) {
                    LogoTitle(height: 46)
                    Text(auth.sessionExpired
                         ? "Your session expired. Sign in again to keep syncing. Everything you saved is still here."
                         : "Sign in with Apple to start a list, or open the one you already have.")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .multilineTextAlignment(.center)
                }
                .padding(.bottom, 36)
                .padding(.top, 72)

                // Apple's sheet closes long before the list is open: the
                // button becomes the same busy pill Welcome shows, saying
                // what's happening, in its place.
                Group {
                    if busy {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small).tint(AppBackground.base)
                            Text("Opening your list\u{2026}")
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(AppBackground.base)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(AppBackground.ink, in: .rect(cornerRadius: Radius.field, style: .continuous))
                        .accessibilityElement(children: .combine)
                        .transition(.opacity)
                    } else {
                        SignInWithAppleButton(.continue) { request in
                            AppleSignIn.prepare(request)
                        } onCompletion: { result in
                            Task { await finishApple(result) }
                        }
                        .signInWithAppleButtonStyle(AppBackground.theme.isLight ? .black : .white)
                        .frame(height: 50)
                        .clipShape(.rect(cornerRadius: Radius.field, style: .continuous))
                        .accessibilityHint("Uses your Apple Account")
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : Motion.quick, value: busy)

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(AppBackground.warning)
                        .padding(.top, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .topTrailing) { closeButton }
        .background { ThemeFill(color: AppBackground.base) }
        .appColorScheme()
    }

    private var closeButton: some View {
        SheetCloseButton { dismiss() }
            .padding(.top, SheetInset.close)
            .padding(.trailing, SheetInset.close)
            .disabled(busy)
    }

    private func finishApple(_ result: Result<ASAuthorization, Error>) async {
        if case .failure(let error) = result, AppleSignIn.isCancellation(error) { return }
        busy = true
        errorMessage = nil
        AccessibilityNotification.Announcement("Opening your list").post()
        do {
            try await AppleSignIn.complete(result)
            // Stays busy on success: whoever presented this closes it as
            // soon as the session lands, and the Apple button shouldn't
            // flash back in the meantime.
            Haptics.success()
        } catch {
            busy = false
            errorMessage = AppleSignIn.message(for: error)
        }
    }
}

#Preview {
    AuthView()
}
