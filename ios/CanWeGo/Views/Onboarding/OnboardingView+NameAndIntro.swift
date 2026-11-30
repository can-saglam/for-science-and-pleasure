import AuthenticationServices
import CoreLocation
import MapKit
import SwiftData
import SwiftUI
import UserNotifications

extension OnboardingView {
    // MARK: Name

    var namePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            headline("What should we\ncall you?")
            lede("First name is plenty. It\u{2019}s how you show up on your list: Added by \(trimmedName.isEmpty ? "Can" : trimmedName).")

            slab {
                TextField("", text: $name, prompt: AppBackground.fieldPrompt("Your first name"))
                    .font(.title3)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focus, equals: .name)
                    .foregroundStyle(AppBackground.ink)
                    .onSubmit(commitName)
                    .onChange(of: name) { _, new in
                        note = nil
                        if new.unicodeScalars.count > 24 {
                            name = String(String.UnicodeScalarView(new.unicodeScalars.prefix(24)))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 15)
            }

            noteLine
        }
    }

    func commitName() {
        guard !trimmedName.isEmpty, !busy else { return }
        if preview { advance(); return }
        busy = true
        note = nil
        Task {
            // Always unlocks, including when the request is cancelled, so
            // a failed attempt can't leave the forward button dead.
            defer { busy = false }
            if let error = await members.setDisplayName(trimmedName) {
                note = error
                return
            }
            advance()
        }
    }

    // MARK: Theme

    /// The look is chosen for them once, from the system appearance, and
    /// only on a fresh install — never over a choice already on disk.
    /// `ThemeStore` already opened on the same pick, so this only writes
    /// it down; set rather than cross-faded, in case it ever differs.
    func preselectTheme() {
        guard !preview, !themes.hasStoredChoice else { return }
        let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
        let dark = (screen?.traitCollection.userInterfaceStyle ?? .dark) != .light
        themes.current = dark ? .midnight : .oat
    }

    /// A row of swatches under the first real card: tap one and the card,
    /// the page and the rest of the app repaint. Lives on the two pages
    /// that show real cards, so the choice is made looking at the thing
    /// it changes.
    var themeSwatches: some View {
        ThemeSwatchRow { option in
            // `preview` paints, `commit` writes: same pair the settings
            // picker uses, without the window snapshot `select` takes.
            themes.preview(option)
            themes.commit()
        }
        .modifier(ColumnClip(on: sideBySide))
        .padding(.top, 4)
    }

    /// The joined page's choice: one theme at a time, named under the
    /// fan, stepped by a swipe, the chevrons or a tap on the name. Each
    /// step repaints the page and the fan as it goes.
    var themeChooser: some View {
        ThemeStepper()
            .frame(maxWidth: sideBySide ? 340 : .infinity)
            .frame(maxWidth: .infinity)
    }
}

/// "Midnight Blue · 1 of 14" between two chevrons. A sideways swipe
/// across it steps too, the name leaning after the finger; the themes
/// go round. VoiceOver adjusts it like a picker wheel.
struct ThemeStepper: View {
    @State private var themes = ThemeStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far a sideways swipe has carried the name.
    @State private var lean: CGFloat = 0
    /// Which way the last step went, for the name to push in from.
    @State private var onward = true

    private var all: [AppTheme] { AppTheme.allCases }
    private var position: Int { all.firstIndex(of: themes.current) ?? 0 }

    var body: some View {
        HStack(spacing: 0) {
            chevron("chevron.left", by: -1)
            Spacer(minLength: 4)
            Button {
                step(1)
            } label: {
                // The new name pushes the old one out the way the swipe went.
                ZStack {
                    label
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .id(themes.current)
                        .transition(reduceMotion ? .opacity : .push(from: onward ? .trailing : .leading))
                }
                .clipped()
                .offset(x: lean)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
            chevron("chevron.right", by: 1)
        }
        .contentShape(.rect)
        .gesture(swipe)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Theme")
        .accessibilityValue("\(themes.current.name), \(position + 1) of \(all.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private var label: Text {
        let name: Text = Text(themes.current.name).fontWeight(.semibold)
        let count: String = "\u{00B7} \(position + 1) of \(all.count)"
        let place: Text = Text(count).foregroundStyle(AppBackground.secondaryInk)
        return Text("\(name) \(place)")
    }

    private func chevron(_ symbol: String, by delta: Int) -> some View {
        Button {
            step(delta)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(AppBackground.secondaryInk)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// Sideways only: a vertical pull still scrolls the page.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                lean = reduceMotion ? 0 : value.translation.width * 0.25
            }
            .onEnded { value in
                let width = value.translation.width
                let sideways = abs(width) > abs(value.translation.height)
                if sideways, abs(width) > 40 || abs(value.predictedEndTranslation.width) > 120 {
                    // Swiping left brings the next one in from the right.
                    step(width < 0 ? 1 : -1)
                }
                withAnimation(Motion.quick.reduced(reduceMotion)) { lean = 0 }
            }
    }

    /// `preview` paints, `commit` writes: the swatch row's pair, without
    /// the window snapshot `select` takes. The page's own theme ease
    /// carries the colours over.
    private func step(_ delta: Int) {
        let next = all[(position + delta + all.count) % all.count]
        onward = delta > 0
        Haptics.selection()
        themes.preview(next)
        themes.commit()
    }
}
