import AuthenticationServices
import CryptoKit
import Foundation
import SwiftUI

/// The Sign in with Apple handshake, from nonce to Supabase session.
///
/// Apple returns an identity token (a JWT signed by Apple) whose audience is
/// this app's bundle id. Supabase verifies it and returns a session. The
/// nonce is generated here, hashed into the request, and sent raw to
/// Supabase so it can confirm the token was minted for exactly this attempt.
@MainActor
enum AppleSignIn {
    /// A raw nonce for one attempt; the request carries its SHA-256.
    static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The raw nonce of the attempt in flight. Kept here, not in the
    /// sign-in screen's state: SwiftUI can rebuild that screen while Apple's
    /// sheet is up (iPhone Duo moving between displays), and a rebuilt
    /// screen would send Supabase a nonce Apple never saw.
    private static var pending: String?

    /// Fills Apple's request for one attempt: scopes and a fresh nonce.
    static func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = makeNonce()
        pending = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = sha256(nonce)
    }

    static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Completes the sign-in from Apple's credential. Throws with a message
    /// fit for the sign-in screen. Cancelling the Apple sheet is not an
    /// error worth showing, so callers should check `isCancellation` first.
    static func complete(_ result: Result<ASAuthorization, Error>) async throws {
        let authorization: ASAuthorization
        switch result {
        case .success(let a): authorization = a
        case .failure(let e): throw e
        }
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8),
              let nonce = pending
        else {
            throw Failure(message: "Apple didn\u{2019}t return a sign-in token. Please try again.")
        }

        try await SupabaseAuth.shared.signInWithApple(
            identityToken: identityToken,
            nonce: nonce,
            appleUserID: credential.user
        )

        // The one and only time Apple provides the name. Persist before
        // anything else can render — a killed app mid-onboarding must not
        // lose it. Existing in-app names win (claimDisplayName is fill-only).
        if let components = credential.fullName {
            let formatter = PersonNameComponentsFormatter()
            formatter.style = .short // "Can", not "Can Saglam" — that's how partners refer to each other
            let name = formatter.string(from: components)
            if !name.isEmpty { await MembersStore.shared.claimDisplayName(name) }
        }
    }

    /// A fresh one-time code from Apple, for account deletion to revoke the
    /// app's Sign in with Apple access. Nil when Apple can't give one (the
    /// person is asked whether to delete anyway); throws only when they cancel.
    static func codeForDeletion(using controller: AuthorizationController) async throws -> String? {
        do {
            let result = try await controller.performRequest(ASAuthorizationAppleIDProvider().createRequest())
            guard case .appleID(let credential) = result,
                  credential.user == SupabaseAuth.appleUserID,
                  let data = credential.authorizationCode
            else { return nil }
            return String(data: data, encoding: .utf8)
        } catch where isCancellation(error) {
            throw error
        } catch {
            return nil
        }
    }

    static func isCancellation(_ error: Error) -> Bool {
        (error as? ASAuthorizationError)?.code == .canceled
    }

    /// Sign-in-screen wording for whatever went wrong. Apple's own errors
    /// are terse codes; the network/Supabase ones already read well.
    static func message(for error: Error) -> String {
        if let failure = error as? Failure { return failure.message }
        if let auth = error as? SupabaseAuth.AuthError { return auth.message }
        if let apple = error as? ASAuthorizationError {
            switch apple.code {
            case .unknown:
                // Apple uses this one code for two different blocks: no
                // Apple Account on the device, or an account that is
                // signed in but still has "Update Apple Account Settings"
                // waiting. The system sheet has already said which.
                return "Apple couldn\u{2019}t start the sign-in. Finish any Apple Account update in Settings, then try again."
            case .notInteractive:
                return "Sign in with Apple needs the screen. Please try again."
            default:
                return "Apple couldn\u{2019}t complete the sign-in. Please try again."
            }
        }
        return SyncProblem(error).message
    }

    /// Asks Apple whether the stored credential is still good. Apple lets
    /// people revoke an app's access in Settings, and a revoked account must
    /// not keep syncing on a token that still happens to refresh. Only
    /// `.revoked` and `.notFound` sign out — `.transferred` and any lookup
    /// failure (offline) leave the session alone.
    static func checkCredentialState() async {
        #if targetEnvironment(simulator)
        // The Simulator's credential lookup returns `.notFound` even for a
        // fresh, valid Sign in with Apple. Email sessions never hit this
        // (no Apple user id); Apple-only on the sim used to bounce straight
        // back to the sign-in screen. Trust the session here — a real
        // phone still checks below.
        return
        #else
        guard let userID = SupabaseAuth.appleUserID else { return }
        let state: ASAuthorizationAppleIDProvider.CredentialState
        do {
            state = try await ASAuthorizationAppleIDProvider().credentialState(forUserID: userID)
        } catch {
            return
        }
        if state == .revoked || state == .notFound {
            SupabaseAuth.shared.signOut()
        }
        #endif
    }
}
