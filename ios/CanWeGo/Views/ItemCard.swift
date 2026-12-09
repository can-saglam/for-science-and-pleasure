import CoreLocation
import SwiftData
import SwiftUI

/// The signature look carried over from the web app: every save wears a
/// gentle wash of its dominant color. Content stays plain; the tint does
/// the talking.
struct ItemCard: View {
    let item: Item
    /// Journal-density variant for We Did Go.
    var compact = false
    /// Under a month in the journal: the day it was, without the month.
    var dayOnly = false
    /// Context-specific meta line ("Closes Fri 29 Aug · venue")
    /// — replaces both the subtitle and the countdown label.
    var meta: String? = nil
    /// Cards stacked so only their top shows (the Plus drawer's fan).
    var oneLineTitle = false
    /// "2,600 km from London" on saves far from home. Off in onboarding,
    /// where home is being chosen (and a replay never saves it).
    var awayHint = true
    /// Grows to the height it's given, text at the top: cards laid side
    /// by side at one height (onboarding's strip).
    var fillsHeight = false

    private var subtitle: String {
        if let meta { return meta }
        return ([cleanVenue, cleanArea, distance].compactMap(\.self))
            .joined(separator: " · ")
    }

    /// Lowercased alphanumerics only — for fuzzy redundancy checks like
    /// "Satos Kitchen Brixton" vs "Sato's Kitchen" + "Brixton".
    private func normalized(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Parsed data occasionally lands a URL in venue/area — never show it.
    private func looksLikeURL(_ s: String) -> Bool {
        s.contains("://") || s.hasPrefix("www.")
            || (s.contains("/") && s.contains(".") && !s.contains(" "))
    }

    private var cleanVenue: String? {
        guard let venue = item.venue?.trimmingCharacters(in: .whitespaces),
              !venue.isEmpty, !looksLikeURL(venue)
        else { return nil }
        let v = normalized(venue)
        // Venue that just restates the title (with or without the area
        // tacked on) adds nothing.
        if v == normalized(item.title) { return nil }
        if let area = item.area, v == normalized(item.title) + normalized(area) { return nil }
        return venue
    }

    private var cleanArea: String? {
        guard let area = item.area?.trimmingCharacters(in: .whitespaces),
              !area.isEmpty, !looksLikeURL(area),
              normalized(area) != normalized(item.title)
        else { return nil }
        // "Bara Café · Peckham" is good; "Satos Kitchen Brixton · Brixton"
        // is not — skip the area when the venue already names it.
        if let venue = cleanVenue, normalized(venue).contains(normalized(area)) { return nil }
        return area
    }

    /// Metres from the user to a place, when we know both. Nil otherwise
    /// (no permission, no fix, or absurd distances while abroad).
    private var meters: Double? {
        guard item.isPlace, !item.isDone, let coord = item.coordinate,
              let here = LocationStore.shared.location
        else { return nil }
        let d = here.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude))
        return d < 100_000 ? d : nil
    }

    /// "1.2 km" for places. Quietly absent when unknown.
    private var distance: String? {
        guard let meters else { return nil }
        if meters < 950 { return "\(Int((meters / 50).rounded() * 50)) m" }
        return String(format: "%.1f km", meters / 1000)
    }

    /// Within a comfortable walk: the one place-side fact worth a badge,
    /// sitting where an event's countdown would.
    private var isNearby: Bool {
        guard !compact, meta == nil, let meters else { return false }
        return meters < 2_000
    }

    /// The badge slot: an event's time label, or "Nearby" for a place.
    private var slotLabel: String? {
        if meta != nil { return nil }
        // In the journal "Ended" says nothing: the day you went, or nothing.
        if compact, item.isDone { return dayOnly ? item.wentDayLabel : item.wentLabel }
        if compact, item.isMissed, let ended = item.endedLabel { return ended }
        if item.source == ItemSource.unread { return "Needs details" }
        if isNearby { return "Nearby" }
        return item.timeLabel
    }

    /// Quiet nudge for undated events — the one gap that actually hides an
    /// item from the calendar. A missing pin is often deliberate
    /// (festivals across town), so it gets no badge.
    private var hints: [String] {
        guard !item.isDone, !compact, meta == nil else { return [] }
        if item.isEvent && item.startsOn == nil && item.endsOn == nil {
            return ["no date found"]
        }
        if awayHint, let away = awayFromHome { return [away] }
        return []
    }

    /// A save somewhere else entirely (a trip, a gig abroad): say so, in
    /// terms of home, so "Happening Friday" is read with the right city in
    /// mind. Only when a home is set; the London fallback isn't a home.
    private var awayFromHome: String? {
        guard HomeStore.shared.isSet,
              let home = HomeStore.shared.home.coordinate,
              let coord = item.coordinate
        else { return nil }
        let km = CLLocation(latitude: home.latitude, longitude: home.longitude)
            .distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude)) / 1000
        guard km >= 150 else { return nil }
        let rounded = km < 1000 ? Int((km / 10).rounded() * 10) : Int((km / 100).rounded() * 100)
        return "\(rounded.formatted()) km from \(HomeStore.shared.home.locality)"
    }

    private var radius: CGFloat { compact ? Radius.compactCard : Radius.card }
    @Environment(\.openSaveID) private var openSaveID
    /// Showing in the side pane beside the list.
    private var isOpen: Bool { openSaveID == item.id }

    private var imageURL: URL? {
        guard !compact else { return nil }
        return item.imageUrl.flatMap(URL.init(string:))
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The pill's width, so the card's last line can keep clear of it.
    @State private var pillWidth: CGFloat = 0

    /// At accessibility text sizes the countdown can't share a line with
    /// the title — it moves below, the way it already does beside a photo.
    private var stackedTimeLabel: Bool {
        imageURL != nil || typeSize.isAccessibilitySize
    }

    /// "Tue · 17:00" for a planned day still ahead.
    private var plan: String? { compact ? nil : item.planPillText }

    private enum Row { case title, subtitle, time, hints }

    /// The bottom line of text, which shares its height with the pill.
    private var lastRow: Row {
        if !hints.isEmpty { return .hints }
        if stackedTimeLabel, slotLabel != nil { return .time }
        if !subtitle.isEmpty { return .subtitle }
        return .title
    }

    /// Nothing under the title: the date is centred beside it. On the
    /// title's baseline the smaller type sat low in a one-line card.
    private var titleAlone: Bool {
        lastRow == .title && !(plan != nil && imageURL == nil)
    }

    /// Beside a photo the pill sits in its bottom corner, past the text's
    /// usual 64 points of room: the last line gives up the rest.
    private func pillRoom(_ row: Row) -> CGFloat {
        guard plan != nil, imageURL != nil, row == lastRow else { return 0 }
        return max(0, pillWidth + 9 + 6 - 64)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 5) {
            HStack(alignment: titleAlone ? .center : .firstTextBaseline, spacing: 10) {
                Text(item.title)
                    .font(.display(compact ? .small : .card))
                    .multilineTextAlignment(.leading)
                    // Big type wraps rather than clips: a truncated title is
                    // a missing title to someone reading at that size.
                    .lineLimit(typeSize.isAccessibilitySize ? nil : (oneLineTitle ? 1 : 2))
                if compact, item.inRotation {
                    Image(systemName: "arrow.trianglehead.2.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .accessibilityLabel("In rotation")
                }
                // With a thumbnail bleeding in from the right, the countdown
                // moves down beside the subtitle so titles keep their room.
                if !stackedTimeLabel, let label = slotLabel {
                    Spacer(minLength: 6)
                    timeText(label)
                }
            }
            .padding(.trailing, pillRoom(.title))
            // No photo: the pill ends the subtitle's line, under the
            // countdown, so the card keeps its height.
            if let plan, imageURL == nil, !typeSize.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if !subtitle.isEmpty { subtitleText }
                    Spacer(minLength: 0)
                    planPill(plan, onPhoto: false)
                }
            } else if !subtitle.isEmpty {
                subtitleText
                    .padding(.trailing, pillRoom(.subtitle))
            }
            if stackedTimeLabel, let label = slotLabel {
                timeText(label)
                    .padding(.top, 1)
                    .padding(.trailing, pillRoom(.time))
            }
            if let plan, imageURL == nil, typeSize.isAccessibilitySize {
                planPill(plan, onPhoto: false)
                    .padding(.top, 2)
            }
            if !hints.isEmpty {
                Text(hints.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(AppBackground.warning)
                    .padding(.trailing, pillRoom(.hints))
            }
        }
        // Wrapped subtitles otherwise inherit a centred alignment and
        // drift off the title's edge at big text sizes.
        .multilineTextAlignment(.leading)
        .padding(.horizontal, compact ? 14 : 16)
        .padding(.vertical, compact ? 10 : 13)
        // Keep text clear of the visible part of the photo.
        .padding(.trailing, imageURL == nil ? 0 : 64)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil,
               alignment: fillsHeight ? .topLeading : .leading)
        .background(alignment: .trailing) {
            if let imageURL {
                bleedImage(imageURL)
                    // Decorative: the text already says everything it shows.
                    .accessibilityHidden(true)
            }
        }
        .background(cardBackground, in: .rect(cornerRadius: radius, style: .continuous))
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if let plan, imageURL != nil {
                planPill(plan, onPhoto: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pillWidth = $0 }
                    .padding(9)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(isOpen ? AppBackground.ink.opacity(0.9) : cardBorder, lineWidth: isOpen ? 2 : 1)
        )
        // Flat before anything fades it: the press dim and the long-press
        // lift apply opacity, which per layer shows the melt as a box.
        .compositingGroup()
        .contentShape(.rect(cornerRadius: radius, style: .continuous))
        // One sentence per card for VoiceOver, in reading order, instead of
        // three separate stops with the countdown detached from its title.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }

    private var accessibilitySummary: String {
        var parts = [item.title]
        if !subtitle.isEmpty { parts.append(subtitle) }
        if let label = slotLabel { parts.append(label) }
        if !compact, let going = item.planSpokenText { parts.append(going) }
        if item.isDone { parts.append(Voice.didGo) }
        else if item.isMissed { parts.append("Missed") }
        parts.append(contentsOf: hints)
        return parts.joined(separator: ". ")
    }

    /// Urgent labels wear a quiet rose badge — folded toward the card color
    /// so it belongs to the theme, instead of a raw system red. "Nearby"
    /// takes the same shape in a calm green.
    private var badgeFold: Double {
        switch AppBackground.theme {
        case .wine, .forest, .moss, .terracotta: return 0.4
        default: return 0.55
        }
    }

    @ViewBuilder
    private func timeText(_ label: String) -> some View {
        let unread = item.source == ItemSource.unread
        if unread || isNearby || item.timeLabelIsUrgent {
            let tint: Color = unread ? AppBackground.warning : isNearby ? AppBackground.nearbyTint : AppBackground.urgentTint
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint.mix(with: AppBackground.theme.ink, by: 0.65))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    // Wine and forest cards are already red- and
                    // green-tinted, so the badge keeps more of its own
                    // colour there to stay distinct from the card.
                    tint.mix(with: cardBackground, by: badgeFold),
                    in: .capsule
                )
        } else {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppBackground.secondaryInk)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
        }
    }

    private var subtitleText: some View {
        Text(subtitle)
            .font(compact ? .caption : .subheadline)
            .foregroundStyle(AppBackground.secondaryInk)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
    }

    /// The planned day. Dark on a photo, where it has to read over any
    /// picture; a quiet wash of ink on a plain card. Solid fills, not a
    /// material: a blur per card is a GPU pass per scrolled frame.
    private func planPill(_ text: String, onPhoto: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .imageScale(.small)
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(onPhoto ? Color.white : AppBackground.ink.opacity(0.75))
        .padding(.leading, 7)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .background(
            onPhoto ? Color.black.opacity(0.6) : AppBackground.ink.opacity(0.08),
            in: .capsule
        )
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .fixedSize()
    }

    /// The source photo bleeding in from the card's right edge, dissolving
    /// into the card color so text never fights it. Dead URLs show nothing.
    ///
    /// Three layers make the melt: a blurred copy of the photo underneath
    /// (so sharp poster edges soften before they fade instead of ghosting
    /// through), the sharp photo fading in over it, and an eased wash of
    /// the card color on top. The blur is baked once per image off the main
    /// thread — a live `.blur` on every card was the priciest GPU pass in
    /// every scrolled frame.
    private func bleedImage(_ url: URL) -> some View {
        MeltImage(url: url, cardBackground: cardBackground)
    }

    // Cards live on the theme base: fold the accent into it and lift it
    // slightly, so every card reads as a tinted panel of the same material
    // rather than a foreign swatch. Mix amounts are tuned per theme.
    /// A journal row wears the theme's own card lift, the same for every
    /// save, so the journal reads as one list rather than a patchwork.
    private var cardBackground: Color {
        compact ? Self.plainBackground : Self.background(item.accentColor)
    }

    /// The theme's card lift with no accent folded in: journal rows, tips.
    static var plainBackground: Color {
        AppBackground.readable(AppBackground.base.mix(with: AppBackground.theme.cardLiftColor, by: AppBackground.theme.cardLiftAmount))
    }

    private var cardBorder: Color { compact ? AppBackground.hairline : Self.border(item.accentColor) }

    static func background(_ accent: Color) -> Color {
        AppBackground.readable(
            AppBackground.base
                .mix(with: accent, by: AppBackground.theme.cardAccentMix)
                .mix(with: AppBackground.theme.cardLiftColor, by: AppBackground.theme.cardLiftAmount)
        )
    }

    static func border(_ accent: Color) -> Color {
        accent.mix(with: AppBackground.theme.ink, by: 0.35).opacity(0.30)
    }
}

/// The card's photo melt, from pre-baked pixels: the blurred underlay comes
/// out of `ImageStore` already rendered, so a scrolled frame composites four
/// cheap layers instead of running a Gaussian blur per card.
private struct MeltImage: View {
    let url: URL
    let cardBackground: Color

    @State private var sharp: UIImage?
    @State private var blurred: UIImage?
    /// Which URL the pair belongs to — rows get recycled with new URLs.
    @State private var loaded: URL?
    /// The pair came in after the card was already showing.
    @State private var late = false

    init(url: URL, cardBackground: Color) {
        self.url = url
        self.cardBackground = cardBackground
        // Memory-only lookups: cold-launch prewarm makes these land without
        // a main-thread disk read.
        if let hit = ImageStore.cached(url) {
            _sharp = State(initialValue: hit)
            _blurred = State(initialValue: ImageStore.cachedMelt(url) ?? hit)
            _loaded = State(initialValue: url)
        }
    }

    var body: some View {
        ZStack {
            if let sharp, let blurred {
                MeltLayers(sharp: sharp, blurred: blurred, cardBackground: cardBackground, width: 150)
            }
        }
        .compositingGroup()
        // On the flattened melt: blurred or faded layer by layer, its
        // multiply had nothing under it and glared white.
        .modifier(LateDevelop(on: late))
        .id(loaded)
        .frame(width: 150)
        .clipped()
        .task(id: url) {
            guard loaded != url else { return }
            let asked = ContinuousClock.now
            guard let pair = await ImageStore.meltPair(url) else { return }
            // A photo off the disk lands within a frame or two of the card
            // and just appears, so scrolling never flickers. One that kept
            // an empty card waiting develops, like the detail sheet's hero.
            let waited = ContinuousClock.now - asked > Self.lateAfter
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                sharp = pair.sharp
                blurred = pair.blurred
                late = waited
                loaded = url
            }
        }
    }

    /// Longer than a disk read and decode takes; shorter than a download.
    private static let lateAfter: Duration = .milliseconds(150)
}

/// A card photo that arrived after its card: it settles in, from soft
/// and a little close to sharp, a shorter take on the hero's develop.
/// Reduce Motion fades it in.
private struct LateDevelop: ViewModifier {
    /// Decided once, as the photo arrives.
    @State private var on: Bool
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(on: Bool) {
        _on = State(initialValue: on)
    }

    func body(content: Content) -> some View {
        if on {
            let unsettled = !arrived && !reduceMotion
            content
                // Opaque, so the blur doesn't fray the melt's edges into
                // a seam against the card.
                .blur(radius: unsettled ? 10 : 0, opaque: true)
                .scaleEffect(unsettled ? 1.04 : 1)
                .animation(.easeOut(duration: 0.35), value: arrived)
                .opacity(arrived ? 1 : 0)
                .animation(.easeOut(duration: reduceMotion ? 0.2 : 0.25), value: arrived)
                .onAppear { arrived = true }
        } else {
            content
        }
    }
}

/// The melt itself, from images already in hand: the list card's, and
/// Siri's, which is drawn once and can't wait for a load. A city pick's
/// chip melts the other way, its photo at the leading edge.
struct MeltLayers: View {
    let sharp: UIImage
    let blurred: UIImage
    let cardBackground: Color
    let width: CGFloat
    var photoLeading = false

    /// From the card colour to the photo.
    private var startPoint: UnitPoint { photoLeading ? .trailing : .leading }
    private var endPoint: UnitPoint { photoLeading ? .leading : .trailing }

    var body: some View {
        if AppBackground.theme.isLight { paper } else { night }
    }

    /// On the papers: the photo sharp from edge to edge, tinted by the
    /// card so a white poster is the card's own paper and not a white
    /// block on it, under one eased wash of the card's colour. No blurred
    /// copy underneath: fading to a dark card that reads as shadow, but
    /// fading to a pale one it's haze, a smeared second image beside the
    /// sharp one.
    private var paper: some View {
        ZStack {
            filled(Image(uiImage: sharp))
            cardBackground
                .blendMode(.multiply)
            LinearGradient(
                stops: Self.easedWash(cardBackground, from: 0.15, to: 0.72),
                startPoint: startPoint,
                endPoint: endPoint
            )
        }
    }

    /// The card's colour, solid up to `from` and gone by `to`, on the
    /// eased (smoothstep) ramp the details' photo uses: a straight ramp
    /// that stops dead reads as a line across a pale photo.
    private static func easedWash(_ color: Color, from: CGFloat, to: CGFloat) -> [Gradient.Stop] {
        let ramp: [(at: CGFloat, opacity: Double)] = [
            (0, 1), (0.06, 0.99), (0.152, 0.94), (0.273, 0.82), (0.394, 0.66),
            (0.545, 0.43), (0.7, 0.22), (0.85, 0.06), (1, 0),
        ]
        return ramp.map { .init(color: color.opacity($0.opacity), location: from + $0.at * (to - from)) }
    }

    /// On the dark themes: a blurred copy under the photo, so sharp poster
    /// edges soften before they fade, the sharp photo coming in over it,
    /// and the card's colour multiplied and washed over both.
    private var night: some View {
        ZStack {
            filled(Image(uiImage: blurred))
            filled(Image(uiImage: sharp))
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.25),
                            .init(color: .black, location: 0.8),
                        ],
                        startPoint: startPoint,
                        endPoint: endPoint
                    )
                )
            // Multiply pulls bright content toward the card color in
            // the melt zone — white posters tint instead of glaring —
            // and leaves the photo untouched at the right edge.
            LinearGradient(
                stops: [
                    .init(color: cardBackground, location: 0),
                    .init(color: cardBackground.mix(with: AppBackground.theme.ink, by: AppBackground.theme.isLight ? 0.06 : 0.5), location: 0.45),
                    .init(color: AppBackground.theme.isLight ? cardBackground : .white, location: 0.95),
                ],
                startPoint: startPoint,
                endPoint: endPoint
            )
            .blendMode(.multiply)
            LinearGradient(
                stops: [
                    .init(color: cardBackground, location: 0),
                    .init(color: cardBackground.opacity(0.95), location: 0.15),
                    .init(color: cardBackground.opacity(0.75), location: 0.3),
                    .init(color: cardBackground.opacity(0.45), location: 0.45),
                    .init(color: cardBackground.opacity(0.18), location: 0.6),
                    .init(color: cardBackground.opacity(0.05), location: 0.75),
                    .init(color: cardBackground.opacity(0), location: 0.9),
                ],
                startPoint: startPoint,
                endPoint: endPoint
            )
        }
    }

    private func filled(_ image: Image) -> some View {
        image
            .resizable()
            .scaledToFill()
            .frame(width: width)
            .clipped()
    }
}

/// The "just saved" moment, played once per `trigger`: a beat for the list
/// to bring the card into view, then the card lifts and settles back, with
/// a soft knock as it comes down. Under Reduce Motion, only the knock.
struct LandingLift: ViewModifier {
    var trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let wait = 0.25
    private static let rise = 0.3

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: trigger) { card, scale in
                card.scaleEffect(scale)
            } keyframes: { _ in
                LinearKeyframe(1, duration: Self.wait)
                SpringKeyframe(reduceMotion ? 1 : 1.03, duration: Self.rise, spring: .snappy)
                SpringKeyframe(1, duration: 0.6, spring: .smooth)
            }
            .task(id: trigger) {
                guard trigger > 0 else { return }
                try? await Task.sleep(for: .seconds(Self.wait + Self.rise))
                guard !Task.isCancelled else { return }
                Haptics.settle(0.6)
            }
    }
}

extension View {
    /// Card rows inside a plain List: invisible chrome, our own spacing.
    func cardListRow() -> some View {
        self
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(.init(top: 5, leading: 20, bottom: 5, trailing: 20))
    }
}

/// A card in a list: tap to open, swipe right to mark done, swipe left to
/// delete, long-press for quick actions.
struct ItemCardRow: View {
    let item: Item
    var compact = false
    var dayOnly = false
    let onOpen: () -> Void

    @Environment(\.modelContext) private var context
    @State private var celebrate = 0
    @Environment(\.openURL) private var openURL
    /// Set when the card is someone else's: the question before deleting it.
    @State private var askDelete: String?
    @State private var paywall: PlusReason?
    @State private var planning = false
    /// The share sheet, which makes this save's link while it opens.
    @State private var sharing = false
    @State private var undoBin = UndoBin.shared
    /// Bumped each time this card lands; plays its lift once.
    @State private var landings = 0

    /// Just arrived (saved, shared in, or brought back): the card lifts and
    /// settles, so the eye finds it.
    private var landed: Bool { undoBin.landed == item.id }

    var body: some View {
        // Haptic fires with the action, not the press state — quick taps in
        // a scrolling list often never register as "pressed".
        Button {
            Haptics.tap()
            onOpen()
        } label: {
            ItemCard(item: item, compact: compact, dayOnly: dayOnly)
                .modifier(LandingLift(trigger: landings))
        }
        // A new save's row usually appears with the landing already set,
        // so appearing counts as well as the change.
        .onAppear { if landed && landings == 0 { landings += 1 } }
        .onChange(of: landed) { _, now in if now { landings += 1 } }
        // `.borderless` lets the list own the drag. A custom press style
        // claims the touch, springs the card, then gives up once the
        // gesture is a scroll — that fight is the jitter on a casual drag.
        .buttonStyle(.borderless)
        // A place not kept yet can be dragged up onto the shelf.
        .modifier(ShelfDraggable(item: item))
        .cardListRow()
        // The swipe gestures, spoken: VoiceOver's rotor gets the same three
        // actions a sighted thumb has.
        .accessibilityHint("Opens the details")
        .accessibilityActions {
            if item.canPutBack {
                Button("Put back") { putBack() }
            } else if !item.isDone && item.canMarkDone {
                Button(Voice.didGo) {
                    celebrate += 1
                    item.markDone()
                    UndoBin.shared.stashDone(item)
                }
            }
            // Been or not: the shelf is a bookmark.
            if item.isPlace {
                if item.inRotation {
                    Button("Take out of rotation") { item.takeOutOfRotation() }
                } else {
                    Button("Keep it in rotation") { item.keepInRotation() }
                }
            }
            if canPlan {
                Button(item.upcomingPlan == nil ? "Plan a day" : "Change plan") { planning = true }
            }
            // The rest of the long-press menu, so nothing there is touch-only.
            if let maps = item.directionsURL {
                Button("Open in \(TransportApp.current.name)") { openURL(maps) }
            }
            if let url = item.url.flatMap(URL.init(string:)) {
                Button("Open link") { openURL(url) }
            }
            Button("Share") { sharing = true }
        }
        .accessibilityAction(named: "Delete") { requestDelete() }
        // No full swipe: a firm scroll-adjacent drag was enough to silently
        // mark an event done (see: Carnival, 7:13am, nobody remembers doing
        // it). The swipe now only reveals the button; done takes a real tap.
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if item.canPutBack {
                Button {
                    Haptics.tap()
                    putBack()
                } label: {
                    Label("Put back", systemImage: "arrow.uturn.backward")
                }
                .tint(AppBackground.swipePutBack)
            } else if !item.isDone && item.canMarkDone {
                Button {
                    celebrate += 1
                    item.markDone()
                    UndoBin.shared.stashDone(item)
                } label: {
                    Label(Voice.didGoBang, systemImage: "checkmark")
                }
                .tint(AppBackground.swipeDone)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                requestDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(AppBackground.swipeDelete)
        }
        .contentShape(.contextMenuPreview, .rect(cornerRadius: compact ? Radius.compactCard : Radius.card, style: .continuous))
        // Lifted to reorder, the card alone, not the clear row around it.
        .contentShape(.dragPreview, .rect(cornerRadius: compact ? Radius.compactCard : Radius.card, style: .continuous))
        .contextMenu {
            if item.canPutBack {
                Button {
                    Haptics.tap()
                    putBack()
                } label: {
                    Label("Put back", systemImage: "arrow.uturn.backward")
                }
            } else if !item.isDone && item.canMarkDone {
                Button {
                    celebrate += 1
                    item.markDone()
                    UndoBin.shared.stashDone(item)
                } label: {
                    Label(Voice.didGoBang, systemImage: "checkmark")
                }
            }
            if item.isPlace {
                if item.inRotation {
                    Button {
                        Haptics.tap()
                        item.takeOutOfRotation()
                    } label: {
                        Label("Take out of rotation", systemImage: "minus.circle")
                    }
                } else {
                    Button {
                        Haptics.success()
                        item.keepInRotation()
                    } label: {
                        Label("Keep it in rotation", systemImage: "arrow.trianglehead.2.clockwise")
                    }
                }
            }
            if canPlan {
                Button {
                    Haptics.tap()
                    planning = true
                } label: {
                    Label(item.upcomingPlan == nil ? "Plan a day" : "Change plan", systemImage: "calendar")
                }
            }
            if let maps = item.directionsURL {
                Link(destination: maps) {
                    Label("Open in \(TransportApp.current.name)", systemImage: "map")
                }
            }
            if let url = item.url.flatMap(URL.init(string:)) {
                Link(destination: url) {
                    Label("Open link", systemImage: "arrow.up.right")
                }
            }
            Section {
                // The menu has closed before the link exists: the sheet
                // opens at once and says it's making one.
                ShareMenuItems(item: item) { sharing = true }
            }
            Button(role: .destructive) {
                requestDelete()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .confirmationDialog(
            askDelete ?? "",
            isPresented: Binding(get: { askDelete != nil }, set: { if !$0 { askDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { delete() }
        }
        .sensoryFeedback(.success, trigger: celebrate)
        .sheet(isPresented: $sharing) {
            ShareSaveSheet(item: item)
                .presentationDetents([.medium, .large])
        }
        .sheet(item: $paywall) { PlusPaywall(reason: $0, incoming: item, onUnlocked: { item.putBack() }) }
        .sheet(isPresented: $planning) { PlanSheet(item: item) }
    }

    private var canPlan: Bool { !item.isDone && (item.canPlan || item.upcomingPlan != nil) }

    /// Back from the journal counts as a new save against a full category.
    private func putBack() {
        if let full = CategoryCap.overflow(item, context: context) {
            paywall = .category(full)
            return
        }
        item.putBack()
    }

    /// Deletion always leaves a five-second Undo behind (toast in ContentView).
    private func requestDelete() {
        if let question = MembersStore.shared.deleteQuestion(for: item) {
            askDelete = question
        } else {
            delete()
        }
    }

    private func delete() {
        Haptics.tap()
        UndoBin.shared.stash(item.snapshot)
        item.softDelete()
    }
}

/// Lifts a To Try place so it can be dropped on the rotation shelf.
private struct ShelfDraggable: ViewModifier {
    let item: Item

    func body(content: Content) -> some View {
        if item.isPlace && !item.inRotation && !item.isTrashed {
            content.onDrag { ShelfDrag.shared.start(item.id) }
        } else {
            content
        }
    }
}
