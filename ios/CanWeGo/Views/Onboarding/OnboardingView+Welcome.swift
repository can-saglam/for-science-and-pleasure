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
            pennedHeadline("Save it from anywhere.", underlining: "anywhere", on: .anywhere)
            pennedLede("Share a link from Instagram, Safari or Maps, or just type a name. It becomes a card with the date and the place.", on: .anywhere)
        }
    }

    var whenPage: some View {
        beatLayout(.when) {
            pennedHeadline("It knows when.", underlining: "when", on: .when)
            pennedLede("What\u{2019}s closing soon moves to the top of your list, and you get a nudge before it\u{2019}s gone.", on: .when)
        }
    }

    var welcomePage: some View {
        beatLayout(.welcome) {
            if auth.sessionExpired && !preview {
                headline("Welcome back.")
                lede("Your session expired. Sign in again to keep syncing. Everything you saved is still here.")
            } else {
                whoHeadline
                pennedLede("Everything you want to go to with the people you go out with, instead of links lost in the group chat.", on: .welcome)
            }
            // Apple's button is the bar's forward control; the page keeps
            // only what the sign-in has to say.
            if showsSignInStatus {
                signInBlock
                    .padding(.top, tight ? 4 : 10)
            }
            legalLine
                .frame(maxWidth: .infinity)
                .padding(.top, tight ? 0 : 4)
        }
        .animation(ease, value: signingIn)
        .animation(ease, value: unreachable)
    }

    /// "One list for" over who it's for, rolling from just you to two to
    /// four while the page is up, the cards' faces following. With Reduce
    /// Motion it says the range at once and doesn't roll. VoiceOver hears
    /// the idea once, not the ticker.
    @ViewBuilder
    var whoHeadline: some View {
        if reduceMotion {
            // Two lines, as the ticker's are: three would push the legal
            // line under the bar on a small phone.
            pennedHeadline("One list for just you,\nor up to four.", underlining: "up to four", on: .welcome)
                .accessibilityLabel("One list for just you, or up to four of you.")
        } else {
            WhoHeadline(penned: penned(.welcome), step: $whoStep)
        }
    }

    // MARK: Pen underline

    /// Has this page's demo made its move, so the key words are underlined
    /// and the lede is up? Straight away with Reduce Motion, and with
    /// VoiceOver, which shouldn't wait on a picture it can't see.
    func penned(_ page: Page) -> Bool {
        reduceMotion || voiceOver || pennedPages.contains(page)
    }

    /// The demo's key move has landed: the logo's pen underlines the words.
    func penKeyWords(on page: Page) {
        pennedPages.insert(page)
    }

    /// The headline, with the words that carry its idea marked for the
    /// pen. Each word is marked on its own and the spaces between them
    /// aren't, so where the phrase wraps the pen underlines each line's
    /// part, and never the space left hanging at a break.
    func pennedHeadline(_ text: String, underlining key: String, on page: Page) -> some View {
        let flat = sideBySide ? text.replacingOccurrences(of: "\n", with: " ") : text
        let drawn = penned(page)
        return PennedWords.marking(key, in: flat)
            .font(.displayBold(.hero))
            .textRenderer(PenUnderline(progress: drawn ? 1 : 0, colour: AppBackground.accent))
            .animation(reduceMotion ? nil : Animation(PenStroke(duration: 0.55)), value: drawn)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The lede rises in once the underline is down.
    func pennedLede(_ text: String, on page: Page) -> some View {
        let drawn = penned(page)
        return lede(text)
            .opacity(drawn ? 1 : 0)
            .offset(y: drawn ? 0 : 6)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(0.45), value: drawn)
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
                    deckSlot(page, height: deckHeight)
                        .padding(.bottom, tight ? 6 : 20)
                    words()
                }
            }
        }
    }

    /// The demo's height in one column. A phone's height takes it whole;
    /// a short display gives it what the words leave, and the demo shrinks
    /// its cards to fit, keeping the gaps between them.
    var deckHeight: CGFloat {
        guard tight else { return BeatDemo.height }
        let words = Self.wordsRoom + (typeSize > .large ? 40 : 0)
        return min(BeatDemo.height, max(200, pageHeight - topInset(in: pageHeight) - words))
    }

    /// What a short display keeps under the demo for the words and the
    /// room over the bar, at the default text size; larger text keeps more.
    static let wordsRoom: CGFloat = 248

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
    /// VoiceOver hears what the first page's demo shows, once, in its
    /// place; the moving parts are hidden.
    func deckSlot(_ page: Page, height: CGFloat) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .anchorPreference(key: DeckSlotKey.self, value: .bounds) { [page: $0] }
            .accessibilityElement()
            .accessibilityLabel(page == .anywhere ? "A name typed in becomes a card with the photo, place and dates." : "")
            .accessibilityAddTraits(.isImage)
            .accessibilityHidden(page != .anywhere)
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
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Part of the fan's picture, capped as the fan is: past
                // that the count no longer fits its disc.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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

    /// Something to say under the lede: a list that couldn't be reached,
    /// a sign-in that failed, or a session that's moving on by itself.
    var showsSignInStatus: Bool {
        unreachable || note != nil || (auth.signedIn && !preview && !appleForward)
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
            } else if auth.signedIn && !preview && !appleForward && note == nil {
                // Signed in, this page has nothing left to ask: it moves
                // on by itself to the first unanswered question.
                HStack(spacing: 10) {
                    ProgressView().tint(AppBackground.ink)
                    Text("Opening your list…")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                .frame(height: 50)
            } else if auth.signedIn, !preview, !appleForward {
                quiet("Try again") {
                    Task { await openLibrary() }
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

    /// Without a session, Sign in with Apple is the bar's way forward:
    /// back on the left, Apple's button across the rest. It stays while
    /// the sign-in runs, as a busy pill, until the page moves on.
    var appleForward: Bool {
        page == .welcome && !unreachable && (needsSignIn || preview || signingIn)
    }

    /// Apple's own button at the bar's height, as a capsule: black on the
    /// papers, white on the dark themes, as the HIG asks. While signing
    /// in it becomes the bar's busy pill, saying what's happening.
    @ViewBuilder
    var appleBarButton: some View {
        if signingIn {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).tint(AppBackground.base)
                Text("Opening your list…")
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(AppBackground.base)
            .frame(maxWidth: .infinity)
            .frame(height: Self.control)
            .glassEffect(.regular.tint(AppBackground.ink), in: .capsule)
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        } else {
            SignInWithAppleButton(.continue) { request in
                AppleSignIn.prepare(request)
            } onCompletion: { result in
                Task { await finishApple(result) }
            }
            .signInWithAppleButtonStyle(themes.current.isLight ? .black : .white)
            // The style is read once when the button is made: a theme
            // switch to or from a paper makes a new one.
            .id(themes.current.isLight)
            .frame(height: Self.control)
            .clipShape(.capsule)
            .accessibilityHint("Uses your Apple Account")
            .disabled(!needsSignIn)
            // Previewing the run (Settings, screenshots): Apple's button
            // is inert, so a tap on it just turns the page.
            .overlay {
                if preview {
                    Color.clear
                        .contentShape(.capsule)
                        .onTapGesture {
                            Haptics.tap()
                            advance()
                        }
                }
            }
            .transition(.opacity)
        }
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

/// Marks the words a headline's pen underline runs under.
struct PennedWords: TextAttribute {
    /// The text, with `key`'s words marked for the pen. Each word is
    /// marked on its own and the spaces between them aren't, so where the
    /// phrase wraps the pen underlines each line's part, and never the
    /// space left hanging at a break.
    static func marking(_ key: String, in text: String) -> Text {
        guard let range = text.range(of: key) else { return Text(verbatim: text) }
        var line = Text(verbatim: String(text[..<range.lowerBound]))
        for (i, word) in key.split(separator: " ").enumerated() {
            if i > 0 { line = Text("\(line) ") }
            line = Text("\(line)\(Text(verbatim: String(word)).customAttribute(PennedWords()))")
        }
        return Text("\(line)\(String(text[range.upperBound...]))")
    }
}

/// The welcome headline: "One list for", then who it's for on a line of
/// its own, rolling over like a split-flap board every 1.8 s, from just
/// you to two to four and round again. The old phrase lifts out of the
/// line as the new one rises into it, and once it lands the pen
/// underlines it afresh. Its own line, so a longer phrase never reflows
/// the words above. Read once by VoiceOver as the whole idea.
struct WhoHeadline: View {
    /// The demo's move has landed: the pen may draw and the phrase roll.
    let penned: Bool
    /// 0 just you, 1 the two of you, 2 all four of you: the demo's faces
    /// follow it.
    @Binding var step: Int

    @State private var inked = false

    private static let phrases = ["just you.", "the two of you.", "all four of you."]
    /// A phrase every 1.8 s, the last half second of which is its landing.
    private static let hold: Duration = .seconds(1.8)
    private static let landing: Duration = .seconds(0.5)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("One list for")
            ZStack(alignment: .leading) {
                phrase
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: .bottom), removal: .move(edge: .top)))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // One line's window: the phrases pass through it.
            .clipped()
            // The pen draws on a clear copy outside the window, so the
            // stroke's dip below the line isn't cut off.
            .overlay(alignment: .leading) {
                phrase
                    .foregroundStyle(.clear)
                    .textRenderer(PenUnderline(progress: inked ? 1 : 0, colour: AppBackground.accent))
                    .animation(inked ? Animation(PenStroke(duration: 0.45)) : nil, value: inked)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.displayBold(.hero))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("One list for just you, or up to four of you.")
        .task(id: penned) { await roll() }
        .onDisappear { step = 0 }
    }

    /// The phrase with its words (not the full stop) marked for the pen.
    /// Shrinks rather than wraps at the largest text sizes.
    private var phrase: some View {
        let text = Self.phrases[step]
        return PennedWords.marking(String(text.dropLast()), in: text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    private func roll() async {
        guard penned else {
            inked = false
            step = 0
            return
        }
        inked = true
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.hold - Self.landing)
            guard !Task.isCancelled else { return }
            var lift = Transaction()
            lift.disablesAnimations = true
            withTransaction(lift) { inked = false }
            withAnimation(Motion.settle) { step = (step + 1) % Self.phrases.count }
            // Underlined again once it has landed.
            try? await Task.sleep(for: Self.landing)
            guard !Task.isCancelled else { return }
            inked = true
        }
    }
}

/// Draws a headline as it is, then the logo's pen line under the words
/// marked `PennedWords`: one slightly bowed stroke per line they sit on,
/// drawn left to right and line after line as `progress` goes 0 to 1.
/// Working from the laid-out runs keeps it under the words wherever the
/// headline wraps, at any text size.
struct PenUnderline: TextRenderer {
    var progress: Double
    var colour: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// The stroke dips a little under the last line.
    var displayPadding: EdgeInsets { EdgeInsets(top: 0, leading: 6, bottom: 8, trailing: 8) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var marks: [CGRect] = []
        for line in layout {
            var mark: CGRect?
            for run in line {
                context.draw(run)
                guard run[PennedWords.self] != nil else { continue }
                // From the baseline down through the descenders.
                let bounds = run.typographicBounds
                let rect = CGRect(x: bounds.rect.minX, y: bounds.origin.y, width: bounds.width, height: bounds.descent)
                mark = mark.map { $0.union(rect) } ?? rect
            }
            if let mark { marks.append(mark) }
        }
        guard progress > 0 else { return }
        let total = marks.reduce(0) { $0 + $1.width }
        var reach = progress * total
        let pen = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
        for mark in marks where reach > 0 {
            let share = min(1, reach / max(mark.width, 1))
            reach -= mark.width
            context.stroke(stroke(under: mark).trimmedPath(from: 0, to: share), with: .color(colour), style: pen)
        }
    }

    /// A hand's line: in a touch low, bowing a little, lifting as it leaves.
    private func stroke(under mark: CGRect) -> Path {
        let y = mark.minY + mark.height * 0.6
        let start = mark.minX - 2
        let width = mark.maxX + 4 - start
        var path = Path()
        path.move(to: CGPoint(x: start, y: y + 1))
        path.addCurve(
            to: CGPoint(x: start + width, y: y - 2),
            control1: CGPoint(x: start + width * 0.35, y: y + 3.5),
            control2: CGPoint(x: start + width * 0.7, y: y + 2.5)
        )
        return path
    }
}

/// The pen's pace: the write-on's minimum-jerk reach over a fixed time.
struct PenStroke: CustomAnimation {
    var duration: TimeInterval

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        guard time < duration else { return nil }
        return value.scaled(by: CanWeGoLogoTimeline.minimumJerk(time / duration))
    }
}
