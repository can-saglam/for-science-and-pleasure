import MapKit
import SwiftUI

/// The home city field, in onboarding and in Settings: Maps' and
/// Weather's "add a city". Suggestions drop out of the field as you type,
/// on the same glass, and nothing is chosen until one is tapped (or
/// Return takes the top one). A choice settles the field into the city
/// itself, with a house like the map's pin and a clear button; tapping it
/// searches again.
///
/// `chosen` is the host's: the field sets it on a pick and clears it on
/// an edit, and a city the host sets (from location) lands the same way.
struct CitySearchField<Focus: Hashable>: View {
    @Binding var text: String
    @Binding var chosen: HomeStore.Home?
    let prompt: String
    let focus: FocusState<Focus?>.Binding
    let focusValue: Focus
    /// The location arrow's lookup is running.
    var locating = false
    /// The arrow shown while the field is empty; nil hides it (location
    /// denied, or a screen that doesn't offer it).
    var onLocate: (() -> Void)? = nil
    /// After a suggestion resolves and `chosen` is set: frame the map,
    /// clear notes. Haptics and the announcement are the field's.
    var onPick: (CityCompleter.Pick) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .body) private var scaledGlyph: CGFloat = 30
    private var glyph: CGFloat { min(scaledGlyph, 44) }
    /// The arrow's glass circle grows with the text a little, and its glyph
    /// stops at the largest standard size, as bar buttons do.
    @ScaledMetric(relativeTo: .body) private var scaledControl: CGFloat = 40
    private var control: CGFloat { min(scaledControl, 52) }

    @State private var completer = CityCompleter()
    /// Typing into a field that still holds a choice (tapped to change it).
    @State private var editing = false
    @State private var selection: TextSelection?
    @State private var resolving: String?
    /// A suggestion that couldn't be opened, kept for Try again.
    @State private var failedPick: CityCompleter.Suggestion?
    @State private var unplaceable = false
    @State private var ward: String?
    /// Return pressed before the newest suggestions arrived.
    @State private var pickTopWhenReady = false
    /// The last city this field settled on, so a host echoing it back
    /// through `chosen` isn't celebrated twice.
    @State private var settled: HomeStore.Home?

    private var showsChoice: Bool { chosen != nil && !editing }
    /// At accessibility sizes the rows' leading marks go, as in system
    /// lists, so a city's name gets the width instead of hyphenating.
    private var showsGlyphs: Bool { !typeSize.isAccessibilitySize }
    /// Where a row's text starts, for its divider.
    private var textInset: CGFloat { showsGlyphs ? 16 + glyph + 12 : 16 }
    private var isFocused: Bool { focus.wrappedValue == focusValue }
    private var hairline: CGFloat { 1 / max(displayScale, 1) }
    private var animation: Animation { Motion.quick.reduced(reduceMotion) }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let chosen, showsChoice {
                    choiceRow(chosen)
                } else {
                    fieldRow
                }
            }
            .transition(.opacity)

            if panelShown {
                Rectangle()
                    .fill(AppBackground.hairline)
                    .frame(height: hairline)
                    .padding(.leading, 16)
                    .transition(.opacity)
                panel
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .animation(animation, value: panelState)
        .animation(animation, value: showsChoice)
        .animation(animation, value: locating)
        .animation(animation, value: text.isEmpty)
        .onChange(of: text) { _, new in typed(new) }
        .onChange(of: chosen) { _, new in
            if let new, new != settled { settle(on: new, ward: nil) }
            if new == nil { ward = nil; settled = nil }
        }
        .onChange(of: completer.suggestions) { _, fresh in
            guard pickTopWhenReady, !completer.isWaiting else { return }
            pickTopWhenReady = false
            if let top = fresh.first { choose(top) }
        }
        .onChange(of: isFocused) { _, now in
            // Leaving the field with the choice untouched puts it back.
            if !now, chosen != nil, editing {
                editing = false
                completer.clear()
            }
        }
    }

    // MARK: The field

    private var fieldRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .foregroundStyle(AppBackground.tertiaryInk)
                .accessibilityHidden(true)
            TextField("", text: $text, selection: $selection, prompt: AppBackground.fieldPrompt(prompt))
                .font(.title3)
                .foregroundStyle(AppBackground.ink)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .textContentType(.addressCity)
                .submitLabel(.search)
                .focused(focus, equals: focusValue)
                .onSubmit(submit)
                .accessibilityLabel(prompt)
            Group {
                if locating {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: max(control, 44), height: max(control, 44))
                } else if !text.isEmpty {
                    clearButton(label: "Clear text") {
                        text = ""
                        focus.wrappedValue = focusValue
                    }
                } else if let onLocate {
                    locationButton(onLocate)
                }
            }
            .transition(.opacity)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 56)
    }

    private func choiceRow(_ home: HomeStore.Home) -> some View {
        HStack(spacing: 12) {
            Button(action: change) {
                HStack(spacing: 12) {
                    if showsGlyphs { houseBadge }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(home.locality)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(AppBackground.ink)
                        if !home.country.isEmpty {
                            Text(home.country)
                                .font(.footnote)
                                .foregroundStyle(AppBackground.secondaryInk)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([home.locality, home.country].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityValue("Selected")
            .accessibilityHint("Search for a different city")
            clearButton(label: "Clear city", action: clearChoice)
        }
        .padding(.leading, showsGlyphs ? 13 : 16)
        .padding(.trailing, 6)
        .frame(minHeight: 56)
    }

    /// The map pin's mark, small: accent disc, white house.
    private var houseBadge: some View {
        Image(systemName: "house.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: glyph, height: glyph)
            .background(AppBackground.accent, in: .circle)
            .accessibilityHidden(true)
    }

    private func clearButton(label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.body)
                .foregroundStyle(AppBackground.tertiaryInk)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The arrow inside the empty field: finds the city from where you are.
    private func locationButton(_ action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: "location.fill")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(AppBackground.ink)
                .frame(width: control, height: control)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .padding(.trailing, 2)
        .accessibilityLabel("Use my location")
    }

    // MARK: The list under it

    /// What hangs under the field, if anything. Its own type so the
    /// panel animates on changes in kind, not on every keystroke.
    private enum PanelState: Equatable {
        case none, ward, failed, unplaceable, empty, rows([String])
    }

    private var panelState: PanelState {
        if showsChoice { return ward == nil ? .none : .ward }
        if failedPick != nil { return .failed }
        if unplaceable { return .unplaceable }
        switch completer.phase {
        case .idle, .searching: return .none
        case .failed: return .failed
        case .empty: return .empty
        case .results: return .rows(completer.suggestions.map(\.id))
        }
    }

    private var panelShown: Bool { panelState != .none }

    @ViewBuilder
    private var panel: some View {
        switch panelState {
        case .none:
            EmptyView()
        case .ward:
            if let ward, let city = chosen?.locality {
                quietRow(icon: "building.2", title: "\(ward) is part of \(city)")
                .transition(.opacity)
            }
        case .failed:
            failedRow.transition(.opacity)
        case .unplaceable:
            quietRow(icon: "mappin.slash", title: "Couldn\u{2019}t find that one on the map", hint: "Try another, or a nearby big city.")
                .transition(.opacity)
        case .empty:
            if case .empty(let query) = completer.phase {
                quietRow(icon: "magnifyingglass", title: "No city called \u{201C}\(query)\u{201D}", hint: "Check the spelling, or try a nearby big city.")
                    .transition(.opacity)
            }
        case .rows:
            VStack(spacing: 0) {
                ForEach(completer.suggestions) { suggestion in
                    if suggestion != completer.suggestions.first {
                        Rectangle()
                            .fill(AppBackground.hairline)
                            .frame(height: hairline)
                            .padding(.leading, textInset)
                    }
                    row(suggestion)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func row(_ suggestion: CityCompleter.Suggestion) -> some View {
        Button {
            choose(suggestion)
        } label: {
            HStack(spacing: 12) {
                if showsGlyphs {
                    Image(systemName: "mappin")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .frame(width: glyph, height: glyph)
                        .background(AppBackground.fill, in: .circle)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.highlightedTitle)
                        .font(.body)
                        .foregroundStyle(AppBackground.ink)
                        .lineLimit(showsGlyphs ? 2 : 4)
                    if !suggestion.subtitle.isEmpty {
                        Text(suggestion.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(AppBackground.secondaryInk)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if resolving == suggestion.id {
                    ProgressView()
                        .controlSize(.small)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(SuggestionRowStyle())
        .transition(.opacity)
        .accessibilityLabel([suggestion.title, suggestion.subtitle].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// A line that never takes a tap: no matches, a ward taken as its
    /// city. Any guidance is for VoiceOver only; on screen the result
    /// speaks for itself.
    private func quietRow(icon: String, title: String, hint: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if showsGlyphs {
                Image(systemName: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppBackground.tertiaryInk)
                    .frame(width: glyph)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.body)
                .foregroundStyle(AppBackground.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
        .accessibilityHint(hint ?? "")
    }

    private var failedRow: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if showsGlyphs {
                    Image(systemName: "wifi.slash")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppBackground.tertiaryInk)
                        .frame(width: glyph)
                        .accessibilityHidden(true)
                }
                Text("Can\u{2019}t search right now. Check your connection.")
                    .font(.subheadline)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                tryAgain()
            } label: {
                Text("Try again")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glass)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
    }

    // MARK: Behaviour

    private func typed(_ new: String) {
        failedPick = nil
        unplaceable = false
        if let chosen, new != chosen.locality {
            // An edit is a new search: the choice goes, and with it the
            // forward button, until another city is picked.
            self.chosen = nil
            editing = false
        }
        guard chosen == nil || editing else { return }
        completer.update(new)
    }

    private func submit() {
        if completer.isWaiting || completer.phase == .searching {
            pickTopWhenReady = true
        } else if let top = completer.suggestions.first {
            choose(top)
        }
    }

    private func choose(_ suggestion: CityCompleter.Suggestion) {
        guard resolving == nil else { return }
        Haptics.selection()
        resolving = suggestion.id
        failedPick = nil
        Task {
            defer { resolving = nil }
            do {
                guard let pick = try await completer.resolve(suggestion) else {
                    unplaceable = true
                    return
                }
                settled = pick.home
                chosen = pick.home
                settle(on: pick.home, ward: pick.ward)
                onPick(pick)
            } catch {
                failedPick = suggestion
            }
        }
    }

    private func tryAgain() {
        if let failedPick {
            choose(failedPick)
        } else {
            completer.retry()
        }
    }

    /// The field becomes the city: keyboard down, list shut, a thump, and
    /// VoiceOver says what was chosen.
    private func settle(on home: HomeStore.Home, ward: String?) {
        settled = home
        self.ward = ward
        editing = false
        pickTopWhenReady = false
        completer.clear()
        if focus.wrappedValue == focusValue { focus.wrappedValue = nil }
        if text != home.locality { text = home.locality }
        Haptics.success()
        let spoken = [home.locality, home.country].filter { !$0.isEmpty }.joined(separator: ", ")
        Task {
            // After the keyboard's own focus change, which would cut it off.
            try? await Task.sleep(for: .milliseconds(400))
            AccessibilityNotification.Announcement("\(spoken), selected").post()
        }
    }

    /// Tapping the chosen city: back to the field, the name selected so
    /// typing replaces it, the suggestions for it open again.
    private func change() {
        Haptics.tap()
        editing = true
        completer.update(text)
        Task {
            await Task.yield()
            focus.wrappedValue = focusValue
            try? await Task.sleep(for: .milliseconds(80))
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }

    private func clearChoice() {
        chosen = nil
        ward = nil
        editing = false
        text = ""
        Task {
            await Task.yield()
            focus.wrappedValue = focusValue
        }
    }
}

/// A suggestion row: the field's glass under it, a soft wash on press.
private struct SuggestionRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AppBackground.fill : .clear)
    }
}
