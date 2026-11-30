import AuthenticationServices
import CoreLocation
import MapKit
import SwiftData
import SwiftUI
import UserNotifications

extension OnboardingView {
    // MARK: Before sign-in

    /// The three pages before sign-in, one idea each over the moving demo:
    /// saving from anywhere, the list knowing when, and sharing it. Sign
    /// in with Apple comes on the third, once the app has been shown. The
    /// same button whether this is a brand new account or a returning
    /// one, because Apple knows which and we don't until the session
    /// lands. New accounts arrive with a name, so the name page is never
    /// asked of them; returning ones skip the whole run.
    var anywherePage: some View {
        beatLayout(.anywhere) {
            headline("Save it from anywhere.")
            lede("Share a link from Instagram, Safari or Maps, or just type a name. It becomes a card with the date and the place.")
        }
    }

    var whenPage: some View {
        beatLayout(.when) {
            headline("It knows when.")
            lede("What\u{2019}s closing soon moves to the top of your list, and you get a nudge before it\u{2019}s gone.")
        }
    }

    var welcomePage: some View {
        beatLayout(.welcome) {
            if auth.sessionExpired && !preview {
                headline("Welcome back.")
                lede("Your session expired. Sign in again to keep syncing. Everything you saved is still here.")
            } else {
                headline("One list for the two of you.")
                lede("Everything you want to go to with the people you go out with, instead of links lost in the group chat.")
            }
            if needsSignIn || unreachable || signingIn || preview || auth.signedIn {
                signInBlock
                    .padding(.top, tight ? 8 : 18)
            }
            legalLine
                .frame(maxWidth: .infinity)
        }
        .animation(ease, value: signingIn)
        .animation(ease, value: unreachable)
    }

    /// The demo over the words; on the open Duo, side by side.
    func beatLayout<Words: View>(_ page: Page, @ViewBuilder words: () -> Words) -> some View {
        Group {
            if sideBySide {
                HStack(alignment: .center, spacing: 48) {
                    deckSlot(page, height: BeatDemo.height)
                    VStack(alignment: .leading, spacing: 14) { words() }
                        .frame(maxWidth: 340, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    deckSlot(page, height: tight ? BeatDemo.height * 0.72 : BeatDemo.height)
                        .padding(.bottom, tight ? 6 : 20)
                    words()
                }
            }
        }
    }

    /// The beat each page before sign-in shows.
    var beat: Int? {
        switch page {
        case .anywhere: 0
        case .when: 1
        case .welcome: 2
        default: nil
        }
    }

    /// iPhone Duo open and held sideways: too wide for one column.
    var sideBySide: Bool { pageWidth >= 760 }

    /// Short of a phone's height: iPhone Duo open or folded, iPhone SE.
    /// The page's height, less the bar and the room over it: ~630 on a
    /// Pro, ~580 on a mini, ~510 folded.
    var tight: Bool { sideBySide || pageHeight < 600 }

    /// Where the demo sits on a page. The demo itself is drawn above the
    /// pages and follows whichever slot is showing.
    func deckSlot(_ page: Page, height: CGFloat) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .anchorPreference(key: DeckSlotKey.self, value: .bounds) { [page: $0] }
            .accessibilityHidden(true)
    }

    /// A short display's fan is shrunk whole, so the titles keep their
    /// phone lines.
    var fanScale: CGFloat { tight ? 0.84 : 1 }

    /// "+2" on the front card's corner: saves beyond the ones a fan shows.
    /// Lands after the last card does.
    @ViewBuilder
    func moreBadge(_ count: Int, dealt: Bool) -> some View {
        if count > 0 {
            Text("+\(count)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AppBackground.base)
                .frame(width: 34, height: 34)
                .background(AppBackground.ink, in: .circle)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                .offset(x: 0, y: -5)
                .scaleEffect(dealt ? 1 : 0.4)
                .opacity(dealt ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.4).delay(0.5), value: dealt)
                .accessibilityLabel("and \(count) more")
        }
    }

    /// The two links App Review looks for under a sign-in button. The
    /// pages ship in the bundle, so this works offline too.
    var legalLine: some View {
        Text("By continuing you agree to the [Terms](cwg://terms) and [Privacy Policy](cwg://privacy).")
            .font(.caption)
            .foregroundStyle(AppBackground.secondaryInk)
            .tint(AppBackground.ink.opacity(0.8))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                legal = url.host() == "terms" ? .terms : .privacy
                return .handled
            })
    }

    var signInBlock: some View {
        VStack(spacing: 14) {
            if unreachable {
                Label("Signed in, but your list couldn\u{2019}t be reached. Check the connection and try again.",
                      systemImage: "wifi.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.warning)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                quiet("Try again") {
                    Task { await openLibrary() }
                }
            } else if signingIn || (auth.signedIn && !preview && note == nil) {
                // Signed in, this page has nothing left to ask: it moves
                // on by itself to the first unanswered question.
                HStack(spacing: 10) {
                    ProgressView().tint(AppBackground.ink)
                    Text("Opening your list…")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                .frame(height: 50)
            } else if auth.signedIn, !preview {
                quiet("Try again") {
                    Task { await openLibrary() }
                }
            } else {
                SignInWithAppleButton(.continue) { request in
                    AppleSignIn.prepare(request)
                } onCompletion: { result in
                    Task { await finishApple(result) }
                }
                .signInWithAppleButtonStyle(themes.current.isLight ? .black : .white)
                .frame(height: 50)
                .clipShape(.rect(cornerRadius: Radius.field, style: .continuous))
                .accessibilityHint("Uses your Apple Account")
                .disabled(!needsSignIn)
                .opacity(needsSignIn || preview ? 1 : 0.6)
                // Previewing the run (Settings, screenshots): Apple's
                // button is inert, so a tap on it just turns the page.
                .overlay {
                    if preview {
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture { advance() }
                    }
                }
            }

            if let note {
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.warning)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    func finishApple(_ result: Result<ASAuthorization, Error>) async {
        if case .failure(let error) = result, AppleSignIn.isCancellation(error) { return }
        signingIn = true
        note = nil
        do {
            // `complete` returns only after Apple's one-time name has
            // been written, so the page order below can trust `hasName`.
            try await AppleSignIn.complete(result)
            Haptics.success()
            await signedInFromFrontDoor()
        } catch {
            note = AppleSignIn.message(for: error)
        }
        signingIn = false
    }

    func openLibrary() async {
        signingIn = true
        note = nil
        await signedInFromFrontDoor()
        signingIn = false
    }

    /// The session just landed. Pull the card, the names and home, then
    /// either hand a returning person straight to the library, or carry
    /// on with only the pages the account still can't answer. If the
    /// card can't be fetched we don't know which pages those are, so
    /// stop here and offer a retry instead of asking a returning person
    /// for a name they already have.
    func signedInFromFrontDoor() async {
        unreachable = false
        await group.refresh()
        // Every account has a group (provisioned at sign-up), so no card
        // means the server wasn't reached, not that there's nothing there.
        guard group.card != nil else {
            unreachable = true
            return
        }
        await members.refresh()
        await HomeStore.shared.refresh()
        if OnboardingGate.isComplete {
            finish()
            return
        }
        if let uid = auth.userId, let existing = members.name(forUser: uid) {
            name = existing
        }
        // Straight from the front door to the first question the account
        // can't answer (a new account arrives with Apple's name, so that
        // is never the name page).
        withAnimation(ease) {
            pages = pageOrder()
            // They came by invite link: `pageOrder` put the code page first,
            // already answered, with the group looked up.
            if let code = JoinGate.pendingCode {
                together = .code
                codeDraft = JoinSheet.formatTyping(code)
                Task { await lookup(code) }
            }
            index = min(1, pages.count - 1)
        }
        if !pages.contains(.home), let home = chosenHome {
            fetchStarters(for: home)
        }
    }
}
