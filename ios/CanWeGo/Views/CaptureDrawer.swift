import SwiftUI

/// What the parser was sent, for the drawer's first status line.
enum CaptureInput {
    case link, text, image

    init(text: String?, hasImage: Bool) {
        if hasImage {
            self = .image
        } else if let text, LinkPeek.firstURL(in: text) != nil {
            self = .link
        } else {
            self = .text
        }
    }
}

/// The wait for the parser, spent building the card in front of you: the
/// drawer's header (photo edge to edge, title, the quiet lines under it)
/// fills in piece by piece — the phone's link preview and on-device guess
/// first, then the parser's fields confirming or correcting them, then its
/// finished card with the photo and the map — and once the card is in, the
/// same drawer is the "Looks right?" preview, with the actions unfolding
/// below. Each piece arrives as the thing it is: the photo develops, words
/// settle into focus, the map finds its street. What the parser is doing
/// is said in the strip underneath (`CaptureStatusPill`), where Save will
/// be. Shared with the share extension.
struct CaptureDrawer<Actions: View>: View {
    /// The parser's card; nil while it's still reading.
    let draft: Item?
    /// The parser's fields while its lookups finish: no photo, map or
    /// colour yet.
    var early: Item? = nil
    /// The on-device model's quick guess.
    var look: Item? = nil
    var peek: LinkPeek? = nil
    /// The picture on the page the parser found for typed words or a
    /// screenshot, read by the phone while the card is finished.
    var foundPhoto: URL? = nil
    let input: CaptureInput
    /// Off in the share extension, where a live map is too much memory.
    var showsMap = true
    /// Said straight under the title once the card is in: "Joyce saved
    /// this yesterday".
    var notice: AnyView? = nil
    /// Opens the form, for a gap the parser left ("No date on the page").
    var editFirst: (() -> Void)? = nil
    /// The words that were sent, as the title until anything better is in.
    var typed: String? = nil
    /// The pasted link's site, "stonenest.org": named in the title's place
    /// until the page's own title is in.
    var site: String? = nil
    /// Shared with the add page's question, so it carries into the title.
    var titleSpace: Namespace.ID? = nil
    /// The photo grows down from the top on arrival rather than being
    /// there already: the add page has no photo to hand over.
    var growsIn = false
    /// The side safe areas the photo runs under (the camera, held
    /// sideways), kept clear by everything else.
    var sideInsets = EdgeInsets()
    @ViewBuilder var actions: () -> Actions

    @State private var choosingPhoto = false
    @State private var grown = false
    /// The drawer was open while the card was read, so its map arrives;
    /// a card that was already finished is simply shown.
    @State private var watched = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// What the parser has said so far.
    private var fields: Item? { draft ?? early }

    private var title: String? {
        let raw = fields?.title ?? peek?.title ?? look?.title ?? typed
        return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
    }

    /// The card's own photo once there's a card: a page's picture the
    /// card didn't keep isn't shown as if it had.
    private var photoURL: URL? {
        guard let draft else { return foundPhoto }
        return draft.imageUrl.flatMap(URL.init(string:))
    }

    /// Room is kept for the map while reading, unless the parser's fields
    /// name nowhere to put a pin.
    private var expectsPlace: Bool {
        guard let early else { return true }
        return early.venue != nil || early.area != nil
    }

    /// While it's reading there's always room for a photo — a placeholder
    /// until one turns up. A card that came back without one folds it away.
    private var showsPhoto: Bool { draft == nil || photoURL != nil }

    /// Fields that land together settle one after another, top to bottom,
    /// and each one word by word; whatever they replace fades.
    private func arrival(_ order: Int) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let delay = Double(order) * 0.07
        return .asymmetric(
            // The fade is for what isn't words: a line's symbol.
            insertion: AnyTransition(WordsSettle(delay: delay))
                .combined(with: .opacity.animation(.easeOut(duration: 0.3).delay(delay))),
            removal: .opacity
        )
    }

    private var retitling: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: AnyTransition(WordsSettle(delay: 0.12)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }

    /// The card's own additions — photo credit, gaps, map — follow the
    /// fields when they all land at once, and come straight in after them.
    private func finishing(_ order: Int) -> AnyTransition {
        arrival(early == nil ? order : order - 6)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsPhoto {
                HeroPhoto(
                    url: photoURL,
                    image: peek?.image,
                    placeholder: draft?.accentColor ?? AppBackground.ink.opacity(0.4),
                    develops: true,
                    // Held a touch close while reading; it eases back as
                    // the card lands.
                    zoom: draft == nil && !reduceMotion ? 1.05 : 1
                )
                .overlay {
                    if draft == nil, peek?.image == nil, foundPhoto == nil {
                        Shimmer(highlight: AppBackground.ink.opacity(0.07)).clipped()
                    }
                }
                // Only the picture grows; the heading is already where
                // it will sit, at the photo's foot.
                .mask(alignment: .top) {
                    Rectangle().scaleEffect(y: grown || !growsIn || reduceMotion ? 1 : 0.001, anchor: .top)
                }
                .accessibilityHidden(true)
                .overlay(alignment: .bottomLeading) {
                    if !typeSize.isAccessibilitySize {
                        heading
                            .padding(.horizontal, 20)
                            .padding(.leading, sideInsets.leading)
                            .padding(.trailing, sideInsets.trailing)
                            .padding(.bottom, 6)
                    }
                }
                .transition(.opacity)
                // At accessibility sizes the title can outgrow the melt and
                // climb under the close button, so it moves below the picture.
                if typeSize.isAccessibilitySize {
                    heading
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                        .padding(.leading, sideInsets.leading)
                        .padding(.trailing, sideInsets.trailing)
                }
            } else {
                // Clears the floating close button, like the detail
                // drawer's header under its toolbar.
                heading
                    .padding(.horizontal, 20)
                    .padding(.top, 92)
                    .padding(.leading, sideInsets.leading)
                    .padding(.trailing, sideInsets.trailing)
            }

            VStack(alignment: .leading, spacing: 20) {
                if draft != nil, let notice {
                    notice
                        .transition(arrival(0))
                }
                summary
                lines
                if showsMap {
                    // The map's place is held from the start, so nothing
                    // under it jumps when it's found.
                    if let draft {
                        if draft.lat != nil, draft.lng != nil {
                            PlaceMap(item: draft, arrives: watched)
                                .transition(.opacity)
                        }
                    } else if expectsPlace {
                        mapPlaceholder
                            .transition(.opacity)
                    }
                }
                if draft != nil {
                    actions()
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(20)
            .padding(.leading, sideInsets.leading)
            .padding(.trailing, sideInsets.trailing)
        }
        .onChange(of: draft != nil) { _, ready in
            guard ready, let draft else { return }
            // What landed, and what can be done with it: "Ready" alone
            // sent VoiceOver hunting for the card.
            let said = [draft.title, draft.dateLine]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            AccessibilityNotification.Announcement(said.isEmpty ? "Ready. Save or edit." : "\(said). Save or edit.").post()
            // The card landing, felt.
            Haptics.settle(1)
        }
        // The first real fields: a lighter touch, so a glance comes back.
        .onChange(of: early != nil) { _, heard in
            if heard, draft == nil { Haptics.settle(0.4) }
        }
        .onAppear {
            watched = draft == nil
            guard growsIn, !grown else { return }
            withAnimation(.spring(duration: 0.6).delay(0.05)) { grown = true }
        }
        .sheet(isPresented: $choosingPhoto) {
            if let draft, let page = pageURL(draft) {
                PagePhotoPicker(page: page, current: draft.imageUrl) { url, colour in
                    draft.imageUrl = url.absoluteString
                    if let colour { draft.colorHex = colour }
                }
            }
        }
    }

    private func pageURL(_ draft: Item) -> URL? {
        guard let url = draft.url.flatMap(URL.init(string:)),
              url.scheme?.hasPrefix("http") == true
        else { return nil }
        return url
    }

    // MARK: - Header

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .leading) {
                if let title {
                    Text(words: title)
                        .font(.displayBold(.sheet))
                        .foregroundStyle(AppBackground.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        // A corrected title settles in as the old one
                        // clears, quickly: two titles in one place read
                        // as a muddle.
                        .id(title)
                        .transition(retitling)
                } else if let site {
                    // The page has a name before it has a title.
                    Text(site)
                        .font(.displayBold(.sheet))
                        .foregroundStyle(AppBackground.ink.opacity(0.3))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .transition(.opacity)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        skeleton(width: 230, height: 20)
                        skeleton(width: 150, height: 20)
                    }
                    .padding(.vertical, 4)
                    .transition(.opacity)
                }
            }
            .matchedTitle(in: titleSpace)

            if let fields {
                subtitle(fields)
                    .transition(arrival(0))
            } else {
                skeleton(width: 120, height: 10)
                    .padding(.vertical, 4)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The detail drawer's line under the title: when it's on, then what
    /// kind of thing it is.
    @ViewBuilder
    private func subtitle(_ draft: Item) -> some View {
        // At accessibility sizes the pair can't share a line without the
        // dot stranded between wrapped halves, so they stack.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        if draft.headerTimeLabel != nil || draft.category != nil {
            layout {
                if let label = draft.headerTimeLabel {
                    Text(words: label)
                        .foregroundStyle(draft.headerTimeLabelIsUrgent ? AppBackground.destructive : AppBackground.secondaryInk)
                }
                if !stacked && draft.headerTimeLabel != nil && draft.category != nil {
                    Text("·").foregroundStyle(AppBackground.secondaryInk.opacity(0.6))
                }
                if let category = draft.category {
                    Text(words: Item.categoryLabel(category)).foregroundStyle(AppBackground.secondaryInk)
                }
            }
            .font(.subheadline.weight(.medium))
        }
    }

    // MARK: - Body

    /// The card's description, as the detail drawer shows it; placeholder
    /// lines hold its place while reading.
    @ViewBuilder
    private var summary: some View {
        if let fields {
            if let text = fields.summary, !text.isEmpty {
                Text(words: text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(arrival(1))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                skeleton(width: 320, height: 10)
                skeleton(width: 290, height: 10)
                skeleton(width: 180, height: 10)
            }
            .padding(.vertical, 4)
            .transition(.opacity)
        }
    }

    /// Dates, venue, area, price and the photo's credit, in the detail
    /// drawer's order. While reading, the first three are placeholders
    /// until the quick guess has them; the parser's fields replace both,
    /// and a line it has nothing for goes away. What's missing is only
    /// said once the card is in: the page's listing can still date it.
    private var lines: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let fields {
                let showings = PlanSheet.showings(of: fields)
                if fields.isEvent, fields.startsOn == nil, fields.endsOn == nil, showings.isEmpty {
                    if draft != nil {
                        gap("calendar", "No date on the page", fix: "Add one", action: editFirst)
                            .transition(finishing(6))
                    } else {
                        line("calendar", nil, placeholder: 150, order: 2)
                    }
                } else if showings.isEmpty {
                    line("calendar", fields.dateLine, order: 2)
                } else {
                    Label {
                        ShowingsLine(showings: showings, dateLine: fields.dateLine)
                    } icon: {
                        icon("calendar")
                    }
                    .font(.subheadline)
                    .transition(arrival(2))
                }
                line("building.2", fields.venue != fields.title ? fields.venue : nil, order: 3)
                line("map", fields.areaLine, order: 4)
                line("banknote", fields.price, order: 5)
                if let draft {
                    if photoURL == nil, pageURL(draft) != nil {
                        gap("photo", "No photo found", fix: "Pick one") { choosingPhoto = true }
                            .transition(finishing(6))
                    }
                }
            } else {
                line("calendar", lookDate, placeholder: 150, order: 0)
                line("building.2", look?.venue, placeholder: 190, order: 1)
                line("map", look?.areaLine, placeholder: 110, order: 2)
            }
        }
    }

    /// A guessed single date reads as that day; "From …" is the card's to say.
    private var lookDate: String? {
        guard let look else { return nil }
        if look.endsOn == nil, let start = look.startsOn {
            return DayString.text(start, date: .abbreviated) ?? start
        }
        return look.dateLine
    }

    @ViewBuilder
    private func line(_ symbol: String, _ text: String?, placeholder width: CGFloat? = nil, order: Int) -> some View {
        if let text {
            Label {
                Text(words: text)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .id(text)
                    .transition(.opacity)
            } icon: {
                icon(symbol)
            }
            .font(.subheadline)
            .transition(arrival(order))
        } else if let width {
            Label {
                skeleton(width: width, height: 10)
            } icon: {
                icon(symbol)
            }
            .font(.subheadline)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }

    /// Something the parser couldn't find, said plainly, with the way to
    /// fill it in beside it.
    private func gap(_ symbol: String, _ text: String, fix: String, action: (() -> Void)?) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(text).foregroundStyle(AppBackground.secondaryInk)
                if let action {
                    Text("·").foregroundStyle(AppBackground.secondaryInk.opacity(0.6))
                    Button(fix) {
                        Haptics.tap()
                        action()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(AppBackground.ink)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                    .padding(.vertical, -12)
                }
            }
        } icon: {
            icon(symbol)
        }
        .font(.subheadline)
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(AppBackground.tertiaryInk)
            .frame(width: 20)
    }

    /// Where the map will be, in the photo placeholder's tone.
    private var mapPlaceholder: some View {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(AppBackground.ink.opacity(0.07))
            .frame(height: 190)
            .overlay { Shimmer(highlight: AppBackground.ink.opacity(0.06)) }
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            .accessibilityHidden(true)
    }

    private func skeleton(width: CGFloat, height: CGFloat) -> some View {
        SkeletonLine(width: width, height: height)
            .overlay { Shimmer(highlight: AppBackground.ink.opacity(0.12)) }
            .clipShape(.capsule)
            .accessibilityHidden(true)
    }
}

/// The wait, in the strip where the card's actions will be: one line
/// saying what the parser is doing, in a glass capsule the Save button
/// grows out of. Give it and the button the same `glassEffectID` inside
/// one `FloatingActions`.
///
/// The line only moves when something has actually turned up: what was
/// sent first; then, once the phone has a preview or a first guess, the
/// details being checked; then, once the parser's fields are in, the photo
/// and the map, which are all that's left.
/// Each new line ticks in letter by letter as the old one lifts away, and
/// the capsule eases to its width. VoiceOver hears the first line once.
struct CaptureStatusPill: View {
    let input: CaptureInput
    /// The fields are in; only the photo and the map are left.
    var finishing = false
    /// A preview of the link, a first guess or the page's picture is in.
    var found = false
    @State private var step = 0
    @Environment(\.floatingRowMatch) private var match
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var phrases: [String] {
        let opener = switch input {
        case .link: "Reading the page…"
        case .text: "Reading what you wrote…"
        case .image: "Reading the screenshot…"
        }
        return [opener, "Checking the details…", "Adding the photo and map…"]
    }

    /// The furthest line what's come in so far allows.
    private var reached: Int {
        if finishing { return 2 }
        return found ? 1 : 0
    }

    /// The capsule's place in the row and its glass are the row's to move,
    /// so the change is made in an animation rather than given one here.
    private func show(_ line: Int) {
        let line = min(line, phrases.count - 1)
        guard line != step else { return }
        // Closing in on a shorter line waits for the old one's last
        // letters to go; a longer one needs the room straight away.
        let shorter = phrases[line].count < phrases[step].count
        let move: Animation = reduceMotion
            ? .easeInOut(duration: 0.25)
            : .spring(duration: 0.55, bounce: 0.24).delay(shorter ? 0.12 : 0)
        withAnimation(move) { step = line }
    }

    var body: some View {
        HStack(spacing: 8) {
            SmallRing()
            // This copy only measures: the capsule is as wide as the line
            // it's showing, and gets there in one move, whatever the
            // letters over it are doing.
            Text(phrases[step])
                .lineLimit(1)
                .fixedSize()
                .hidden()
                .overlay(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        Text(phrases[step])
                            .lineLimit(1)
                            .fixedSize()
                            .id(step)
                            .transition(reduceMotion ? .opacity : AnyTransition(TickerTransition()))
                    }
                }
        }
        .font(.subheadline)
        .foregroundStyle(AppBackground.secondaryInk)
        .padding(.horizontal, 20)
        .frame(minHeight: match?.height ?? 54)
        // A line can be wider than the capsule for a moment, on the way
        // to a longer one or from one: it melts at the edge rather than
        // being cut by it.
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
            }
        }
        // The ring and the letters ride with the capsule's edge as it moves.
        .geometryGroup()
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phrases[step])
        .task {
            AccessibilityNotification.Announcement(phrases[0]).post()
        }
        .onChange(of: reached, initial: true) { _, line in
            if line > step { show(line) }
        }
    }
}

extension View {
    /// The add page's question and the drawer's title are one thing on
    /// screen: whichever is showing takes the other's place. Position
    /// only, from the top-leading corner: matching sizes would rewrap the
    /// words mid-move.
    @ViewBuilder
    func matchedTitle(in space: Namespace.ID?) -> some View {
        if let space {
            matchedGeometryEffect(id: "captureTitle", in: space, properties: .position, anchor: .topLeading)
        } else {
            self
        }
    }
}
