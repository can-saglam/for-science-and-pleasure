import SwiftUI

/// The three pages before sign-in show the app at work, with made-up
/// saves: a typed name built into a card the way the capture drawer
/// builds one, the list putting what's closing first, then the same list
/// shared, its cards marked with whoever it's shared with. One view across
/// the three, drawn above the pages, so the cards carry over from one
/// page to the next instead of fading out. Real `ItemCard`s, spaced and
/// shadowed as the library lays them out, so the look is exactly the
/// library's.
struct BeatDemo: View {
    /// 0: from anywhere, 1: it knows when, 2: better together.
    let beat: Int
    let still: Bool
    /// The welcome headline's ticker: 0 "just you", 1 "the two of you",
    /// 2 "all four of you". The cards' faces follow it.
    var people = 0
    /// The beat's key move has landed (the card in, the list sorted, the
    /// new save arrived): the page underlines its headline's key words.
    var onKeyMove: () -> Void = {}

    @Environment(\.scenePhase) private var scenePhase

    // Beat 0: the capture drawer in miniature.
    @State private var typed = 0
    @State private var composing = false
    @State private var pressed = false
    @State private var drawerIn = false
    @State private var developed = false
    @State private var titled = false
    @State private var placed = false
    @State private var dated = false
    @State private var pinned = false
    @State private var cardIn = false
    // Beats 1 and 2.
    @State private var sorted = false
    @State private var arrived = false
    /// How many of `seats` show a face.
    @State private var faces = 0
    /// The ticker has been round once: later pops aren't felt.
    @State private var cycled = false

    /// A card's height at its designed size: the tallest sample (a
    /// countdown pill under the place) needs 99.
    static let cardHeight: CGFloat = 100
    /// The library's gap between cards, kept at 10 points on screen
    /// however far the stage is shrunk.
    static let gap: CGFloat = 10
    /// Room over the top card for its faces, which sit up on its corner.
    static let faceRise: CGFloat = 6
    /// The demo at full size; a short display scales the cards down, never
    /// the gaps between them.
    static let height: CGFloat = faceRise + cardHeight * 3 + gap * 2

    /// How far a stage of `height` points shrinks its cards.
    static func scale(for height: CGFloat) -> CGFloat {
        min(1, max(0.4, (height - faceRise - gap * 2) / (cardHeight * 3)))
    }

    var body: some View {
        GeometryReader { geo in
            let scale = Self.scale(for: geo.size.height)
            // The gap in the stage's own units, so that it's 10 on screen.
            let gap = Self.gap / scale
            stage(gap: gap)
                .padding(.top, Self.faceRise / scale)
                .frame(width: geo.size.width / scale, height: geo.size.height / scale, alignment: .top)
                .scaleEffect(scale, anchor: .topLeading)
        }
        // A picture of the list on a fixed stage, hidden from VoiceOver
        // (the page's slot describes it): its cards keep their designed
        // size so their words stay inside them. The page's own words
        // beside it still grow.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
        .task(id: beat) { await run() }
        .task(id: people) { await seat() }
    }

    // MARK: Stage

    private func stage(gap: CGFloat) -> some View {
        ZStack(alignment: .top) {
            ForEach(Self.cards) { card in
                let spot = place(card, gap: gap)
                ItemCard(item: card.item, awayHint: false, fillsHeight: true)
                    .frame(height: Self.cardHeight)
                    .overlay(alignment: .topTrailing) { faceRow(for: spot.row) }
                    .shadow(color: .black.opacity(AppBackground.theme.isLight ? 0.08 : 0.25), radius: 10, y: 6)
                    // Lands a touch from above with the Settle spring; one
                    // leaving fades as it slips away.
                    .scaleEffect(spot.shown ? 1 : 0.97)
                    .opacity(spot.shown ? 1 : 0)
                    .offset(y: spot.shown ? 0 : spot.away)
                    .animation(spot.shown ? Motion.settle : .easeIn(duration: 0.3), value: spot.shown)
                    // Moves between rows take the page's animation: a glide.
                    .offset(y: spot.y)
                    .zIndex(spot.z)
            }
            if beat == 0 {
                capture(gap: gap)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    // MARK: Beat 0, the capture drawer

    /// The words typed into the bar, a letter at a time.
    private static let typing = "anish kapoor hayward"

    /// The bar, then the drawer that grows out of it, both centred on the
    /// middle row, where the finished card lands.
    @ViewBuilder
    private func capture(gap: CGFloat) -> some View {
        let middle = Self.cardHeight * 1.5 + gap
        composer
            .opacity(composing ? 1 : 0)
            .offset(y: composing ? 0 : (drawerIn ? 10 : 6))
            .offset(y: middle - Self.composerHeight / 2)
        drawer
            .scaleEffect(drawerIn ? 1 : (cardIn ? 0.97 : 0.96))
            .opacity(drawerIn ? 1 : 0)
            .offset(y: middle - Self.drawerHeight / 2)
    }

    private static let composerHeight: CGFloat = 48

    /// The add page's composer: one bar of glass, + on the left, the
    /// typing, and the send disc that lights once there's something to send.
    private var composer: some View {
        let lit = typed > 0
        return HStack(spacing: 2) {
            Image(systemName: "plus")
                .font(.title3.weight(.medium))
                .frame(width: 40, height: 40)
                .padding(.leading, 4)
            HStack(spacing: 1) {
                Text(verbatim: String(Self.typing.prefix(typed)))
                    .lineLimit(1)
                Caret(on: composing && !pressed)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.up")
                .font(.subheadline.weight(.bold))
                .frame(width: 30, height: 30)
                .foregroundStyle(lit ? AnyShapeStyle(AppBackground.onProminent) : AnyShapeStyle(AppBackground.tertiaryInk))
                .background(Capsule().fill(lit ? AppBackground.prominent.opacity(0.92) : AppBackground.wash(0.16)))
                .scaleEffect(pressed ? 0.85 : 1)
                .padding(.trailing, 9)
        }
        .foregroundStyle(AppBackground.ink)
        .frame(height: Self.composerHeight)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.panel, style: .continuous))
    }

    private static let drawerHeight: CGFloat = 232
    private static let photoHeight: CGFloat = 136

    private var anish: Item { Self.cards.first { $0.id == "anish" }!.item }

    /// The capture drawer's header and lines, smaller: the photo
    /// developing edge to edge with the title at its foot, then the place
    /// with its pin, then the dates.
    private var drawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeroPhoto(
                url: nil,
                image: developed ? UIImage(named: "SampleAnish") : nil,
                placeholder: AppBackground.ink.opacity(0.4),
                height: Self.photoHeight,
                develops: true
            )
            .overlay {
                if !developed {
                    Shimmer(highlight: AppBackground.ink.opacity(0.07)).clipped()
                }
            }
            .overlay(alignment: .bottomLeading) {
                ZStack(alignment: .leading) {
                    if titled {
                        Text(words: anish.title)
                            .font(.displayBold(.sheet))
                            .lineLimit(1)
                            .transition(.asymmetric(insertion: AnyTransition(WordsSettle()), removal: .opacity))
                    } else {
                        skeleton(width: 170, height: 20)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "building.2")
                        .foregroundStyle(AppBackground.tertiaryInk)
                        .frame(width: 20)
                    ZStack(alignment: .leading) {
                        if placed {
                            Text(words: "Hayward Gallery \u{00B7} Southbank")
                                .foregroundStyle(AppBackground.secondaryInk)
                                .lineLimit(1)
                                .transition(.asymmetric(insertion: AnyTransition(WordsSettle()), removal: .opacity))
                        } else {
                            skeleton(width: 180, height: 10)
                                .transition(.opacity)
                        }
                    }
                    Spacer(minLength: 0)
                    pin
                }
                .font(.subheadline)
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .foregroundStyle(AppBackground.tertiaryInk)
                        .frame(width: 20)
                        .font(.subheadline)
                    datePill
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .frame(height: Self.drawerHeight, alignment: .top)
        .foregroundStyle(AppBackground.ink)
        .background(AppBackground.sheet)
        .clipShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                .strokeBorder(AppBackground.ink.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(AppBackground.theme.isLight ? 0.08 : 0.25), radius: 10, y: 6)
    }

    /// "Until 2 Dec", popping in once the place is known.
    private var datePill: some View {
        let end = anish.endsOn.flatMap { DayString.text($0) } ?? ""
        return Text("Until \(end)")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(AppBackground.ink.opacity(0.1), in: .capsule)
            .scaleEffect(dated ? 1 : 0.5, anchor: .leading)
            .opacity(dated ? 1 : 0)
    }

    /// The place found: a pin dropping in from just above, as the detail
    /// map's does, landing with a small bounce.
    private var pin: some View {
        Image(systemName: "mappin.circle.fill")
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, anish.accentColor)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            .offset(y: pinned ? 0 : -26)
            .opacity(pinned ? 1 : 0)
            .padding(.trailing, 2)
    }

    private func skeleton(width: CGFloat, height: CGFloat) -> some View {
        SkeletonLine(width: width, height: height)
            .overlay { Shimmer(highlight: AppBackground.ink.opacity(0.12)) }
            .clipShape(.capsule)
    }

    // MARK: Faces

    struct Person {
        var initial: String
        var colour: String
    }

    /// Who marks which row's card, in the order they appear: you and
    /// Joyce for two, then Sam and one more for four.
    private static let seats: [(row: Int, who: Person)] = [
        (0, Person(initial: "C", colour: "coral")),
        (1, Person(initial: "J", colour: "mint")),
        (2, Person(initial: "S", colour: "amber")),
        (0, Person(initial: "A", colour: "lilac")),
    ]

    /// Faces showing for each step of the ticker.
    private static let headcount = [0, 2, 4]

    private func faceRow(for row: Int?) -> some View {
        HStack(spacing: -8) {
            ForEach(Array(Self.seats.enumerated()), id: \.offset) { index, seat in
                if seat.row == row {
                    let up = beat == 2 && index < faces
                    face(seat.who)
                        .scaleEffect(up ? 1 : 0.3)
                        .opacity(up ? 1 : 0)
                }
            }
        }
        .offset(x: 6, y: -6)
    }

    private func face(_ who: Person) -> some View {
        Text(who.initial)
            .font(.caption.weight(.bold))
            .foregroundStyle(AvatarColour.initial(who.colour))
            .frame(width: 28, height: 28)
            .background(AvatarColour.color(who.colour), in: .circle)
            .overlay(Circle().strokeBorder(AppBackground.base, lineWidth: 2))
    }

    /// The ticker named more people: their faces pop in one after another,
    /// 90 ms apart. Back to "just you", they all leave at once, quickly.
    private func seat() async {
        guard beat == 2, !still else { return }
        let target = Self.headcount[min(max(people, 0), Self.headcount.count - 1)]
        if target < faces {
            withAnimation(.easeOut(duration: 0.2)) { faces = target }
            if target == 0 { cycled = true }
            return
        }
        while faces < target {
            withAnimation(Motion.settle) { faces += 1 }
            if !cycled { feel(0.4) }
            guard await pause(0.09) else { return }
        }
    }

    // MARK: Where each card sits

    private struct Spot {
        var y: CGFloat
        var shown: Bool
        /// Where it waits, from its place, while it isn't shown: just
        /// above to land, further up to arrive as a new save, below to leave.
        var away: CGFloat = -4
        var z: Double = 0
        var row: Int?
    }

    private func row(_ i: Int, gap: CGFloat) -> CGFloat { CGFloat(i) * (Self.cardHeight + gap) }

    /// The list on the second page, before and after it sorts, and on the
    /// third, before and after the new save. Anish Kapoor keeps the middle
    /// row it landed on in the first, then rises over the gig: closing
    /// soonest, it goes first.
    private var listOrder: [String] {
        if beat == 2 { return arrived ? ["openHouse", "anish", "polica"] : ["anish", "polica", "toor"] }
        if beat == 1 { return sorted ? ["anish", "polica", "toor"] : ["polica", "anish", "toor"] }
        return []
    }

    private func place(_ card: Demo, gap: CGFloat) -> Spot {
        if beat == 0 {
            // Only the card the drawer becomes; the rest wait where the
            // next page shows them.
            if card.id == "anish" { return Spot(y: row(1, gap: gap), shown: cardIn) }
            if card.id == "openHouse" { return Spot(y: 0, shown: false, away: -24) }
            return Spot(y: row(card.id == "polica" ? 0 : 2, gap: gap), shown: false)
        }
        if let i = listOrder.firstIndex(of: card.id) {
            // The one rising passes over the others.
            return Spot(y: row(i, gap: gap), shown: true, z: card.id == "anish" ? 1 : 0, row: i)
        }
        // A new save on its way in from above, or the last one leaving
        // from the bottom, sliding down as it fades.
        if card.id == "openHouse" { return Spot(y: 0, shown: false, away: -24) }
        return Spot(y: row(2, gap: gap), shown: false, away: 14)
    }

    // MARK: Timing

    private func run() async {
        if still {
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) {
                resetCapture(done: beat == 0)
                sorted = beat >= 1
                arrived = beat == 2
                // Reduce Motion shows the two of you, without the ticker.
                faces = beat == 2 ? Self.headcount[1] : 0
            }
            return
        }
        switch beat {
        case 0:
            await capture()
        case 1:
            withAnimation(Motion.glide) {
                resetCapture(done: true)
                faces = 0
                arrived = false
                sorted = false
            }
            guard await pause(1.2) else { return }
            withAnimation(Motion.glide) { sorted = true }
            // Felt as the cards come down into their new places.
            guard await pause(0.6) else { return }
            feel(0.4)
            guard await pause(0.3) else { return }
            onKeyMove()
        default:
            cycled = false
            withAnimation(Motion.glide) {
                resetCapture(done: true)
                sorted = true
                arrived = false
                faces = 0
            }
            guard await pause(0.9) else { return }
            // The new save comes in at the top; the others glide down to
            // make room and the last one slips away.
            withAnimation(Motion.glide) { arrived = true }
            guard await pause(0.45) else { return }
            feel(0.8)
            guard await pause(0.35) else { return }
            onKeyMove()
        }
    }

    /// Beat 0's state: all gone, or only the finished card.
    private func resetCapture(done: Bool) {
        typed = done ? Self.typing.count : 0
        composing = false
        pressed = false
        drawerIn = false
        developed = done
        titled = done
        placed = done
        dated = done
        pinned = done
        cardIn = done
    }

    /// What the capture drawer does, a beat faster: a name typed and sent,
    /// the drawer reading it (shimmer, the photo developing, the words
    /// settling, the date, the pin), then the finished card landing where
    /// the list will show it. It plays once each time the page comes up
    /// and then holds the card: the lede wants reading, not another round.
    private func capture() async {
        withAnimation(.easeOut(duration: 0.3)) {
            resetCapture(done: false)
            faces = 0
            sorted = false
            arrived = false
        }
        guard await pause(0.35) else { return }
        withAnimation(.easeOut(duration: 0.3)) { composing = true }
        guard await pause(0.35) else { return }
        for n in 1...Self.typing.count {
            typed = n
            guard await pause(0.045) else { return }
        }
        guard await pause(0.25) else { return }
        withAnimation(Motion.quick) { pressed = true }
        guard await pause(0.12) else { return }
        withAnimation(Motion.quick) { pressed = false }
        guard await pause(0.08) else { return }
        withAnimation(.easeOut(duration: 0.3)) { composing = false }
        withAnimation(Motion.settle) { drawerIn = true }
        guard await pause(0.9) else { return }
        // The photo develops: the first thing the reading finds, felt.
        withAnimation(.easeOut(duration: 0.35)) { developed = true }
        feel(0.4)
        guard await pause(0.4) else { return }
        withAnimation(.easeOut(duration: 0.2)) { titled = true }
        guard await pause(0.25) else { return }
        withAnimation(.easeOut(duration: 0.2)) { placed = true }
        guard await pause(0.35) else { return }
        withAnimation(Motion.settle) { dated = true }
        guard await pause(0.2) else { return }
        withAnimation(.spring(duration: 0.6, bounce: 0.45)) { pinned = true }
        guard await pause(0.8) else { return }
        // The drawer gives way to the card it made.
        withAnimation(.easeOut(duration: 0.3)) { drawerIn = false }
        cardIn = true
        guard await pause(0.3) else { return }
        feel(0.8)
        guard await pause(0.3) else { return }
        onKeyMove()
    }

    /// A soft knock as something lands, only while it can be seen: the
    /// task stops with the page, and a backgrounded app feels nothing.
    private func feel(_ intensity: CGFloat) {
        guard !still, scenePhase == .active else { return }
        Haptics.settle(intensity)
    }

    /// Sleeps, and says whether the page is still up.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }

    // MARK: Sample saves

    struct Demo: Identifiable {
        var id: String
        var item: Item
    }

    /// Dated from today, so the badges read the same whenever it's opened.
    /// Photos come from the bundle, handed to the image cache under
    /// made-up URLs so the cards draw them through the ordinary melt.
    static let cards: [Demo] = {
        let day = { (n: Int) in DayString.addingDays(n, to: DayString.today()) }
        func photo(_ asset: String) -> String? {
            let url = URL(string: "cwg-sample://\(asset.lowercased())")!
            guard let image = UIImage(named: asset) else { return nil }
            ImageStore.seed(image, for: url)
            return url.absoluteString
        }
        func event(_ title: String, venue: String?, area: String, category: String,
                   from: Int, to: Int, colour: String, asset: String) -> Item {
            let item = Item()
            item.kind = Item.Kind.event
            item.title = title
            item.venue = venue
            item.area = area
            item.category = category
            item.startsOn = day(from)
            item.endsOn = day(to)
            item.colorHex = colour
            item.imageUrl = photo(asset)
            return item
        }
        return [
            Demo(id: "toor", item: event("Salman Toor", venue: "Courtauld Gallery", area: "Strand", category: "exhibition",
                                         from: -20, to: 23, colour: "#3F6E4A", asset: "SampleToor")),
            Demo(id: "polica", item: event("Poli\u{00E7}a", venue: "EartH", area: "Dalston", category: "gig",
                                           from: 4, to: 4, colour: "#B8892E", asset: "SampleGig")),
            Demo(id: "anish", item: event("Anish Kapoor", venue: "Hayward Gallery", area: "Southbank", category: "exhibition",
                                          from: -40, to: 2, colour: "#B44A2C", asset: "SampleAnish")),
            Demo(id: "openHouse", item: event("Open House Festival", venue: nil, area: "London", category: "festival",
                                              from: 1, to: 1, colour: "#7A4FB4", asset: "SampleOpenHouse")),
        ]
    }()
}

/// The text field's caret, blinking while the name is typed.
private struct Caret: View {
    let on: Bool
    @State private var blink = false

    var body: some View {
        Capsule()
            .fill(AppBackground.accent)
            .frame(width: 2, height: 20)
            .opacity(on && !blink ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { blink = true }
            }
    }
}
