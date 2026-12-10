import SwiftUI

/// A few things to go to in the home city, in one row that scrolls
/// sideways. A tap opens the add sheet on it: its stored card when the
/// server has one, otherwise its link, read as if shared in.
struct SuggestionChips: View {
    let picks: [ParseClient.Suggestion]
    /// Set while the city's events are still being searched for.
    var finding: String? = nil

    var body: some View {
        PickStrip(spacing: 10) {
            if let finding { FindingChip(city: finding, tile: true) }
            ForEach(picks) { s in
                PickChip(pick: s, tile: true, hint: "Adds it to your list") { Self.open(s) }
            }
        }
    }

    static func open(_ s: ParseClient.Suggestion) {
        CaptureGate.pendingPick = s
        NotificationCenter.default.post(name: .cwgCaptureImage, object: nil)
    }
}

/// Where a new city's events will be, while they're searched for: a chip
/// (or tile) the size of the others, so the row doesn't look empty or
/// broken, and takes its place when they arrive.
struct FindingChip: View {
    let city: String
    var tile = false

    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 72
    @Environment(\.dynamicTypeSize) private var typeSize

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card, style: .continuous) }

    var body: some View {
        Group {
            if tile {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(AppBackground.secondaryInk)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .frame(maxWidth: .infinity)
                    Text("Finding what\u{2019}s on in \(city)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.ink)
                        .lineLimit(3)
                    Text("Takes a minute or two")
                        .font(.footnote)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .lineLimit(2)
                }
                .padding(12)
                .frame(width: PickChip.tileWidth(typeSize), alignment: .leading)
                .frame(minHeight: PickChip.tileHeight, maxHeight: .infinity)
            } else {
                HStack(spacing: 11) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(AppBackground.secondaryInk)
                        .frame(width: side * 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Finding what\u{2019}s on in \(city)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppBackground.ink)
                        Text("Takes a minute or two")
                            .font(.caption)
                            .foregroundStyle(AppBackground.secondaryInk)
                    }
                    .lineLimit(1)
                }
                .padding(.leading, 12)
                .padding(.trailing, 14)
                .frame(minHeight: side)
                .frame(maxWidth: 300, alignment: .leading)
            }
        }
        .background(AppBackground.fill, in: shape)
        .overlay {
            shape.strokeBorder(AppBackground.ink.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Finding what\u{2019}s on in \(city). Takes a minute or two.")
    }
}

/// One row of picks that scrolls sideways, chip by chip, and runs on past
/// its container to the screen's edges. Every chip takes the tallest
/// one's height, so a row of tiles lines up top and bottom.
struct PickStrip<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: spacing) { content() }
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
    }
}

/// One city pick. As a chip (the first-save page's): its picture melting
/// in from the left edge the way a saved card's does from the right, the
/// title, when and where, then what it is. As a tile (Trending in): the In
/// rotation shelf's card, in the picture's own colours, with the name at
/// its foot. Tinted from the picture's colour, like a card.
/// Ticked, it takes an ink outline and a check over the picture.
struct PickChip: View {
    let pick: ParseClient.Suggestion
    var on = false
    /// The trending version: a tile the size of the In rotation shelf's.
    var tile = false
    let hint: String
    let action: () -> Void

    /// The chip's height, and where the text starts: the photo stays
    /// sharp across about this much before it fades under the text.
    @ScaledMetric(relativeTo: .subheadline) private var side: CGFloat = 72
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var photo: (sharp: UIImage, blurred: UIImage)?

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card, style: .continuous) }

    private var accent: Color {
        pick.color.flatMap(Color.init(hex:)) ?? Item.fallbackAccent(pick.url)
    }

    private var url: URL? { pick.image.flatMap(URL.init(string:)) }

    private var detail: String? {
        let parts = [Suggestions.when(pick), Suggestions.shared.whereText(pick)].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A tile's one line: an event's dates, a place's area, else what it is.
    private var tileDetail: String? {
        let first = pick.kind == Item.Kind.event
            ? Suggestions.when(pick) ?? Suggestions.shared.whereText(pick)
            : Suggestions.shared.whereText(pick)
        return first ?? kindLabel
    }

    /// "Festival", "Restaurant": the same word as a filter chip. Absent
    /// on a pick stored before this line existed.
    private var kindLabel: String? {
        guard let category = pick.category?.trimmingCharacters(in: .whitespacesAndNewlines),
              !category.isEmpty else { return nil }
        return Item.categoryLabel(category)
    }

    private var about: String? {
        guard let about = pick.about?.trimmingCharacters(in: .whitespacesAndNewlines), !about.isEmpty else { return nil }
        return about
    }

    private var glyph: String { pick.kind == Item.Kind.event ? "ticket" : "mappin.and.ellipse" }

    init(pick: ParseClient.Suggestion, on: Bool = false, tile: Bool = false, hint: String, action: @escaping () -> Void) {
        self.pick = pick
        self.on = on
        self.tile = tile
        self.hint = hint
        self.action = action
        if let url = pick.image.flatMap(URL.init(string:)), let sharp = ImageStore.cached(url) {
            _photo = State(initialValue: (sharp, ImageStore.cachedMelt(url) ?? sharp))
        }
    }

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Group {
                if tile { tileLabel } else { chipLabel }
            }
            .overlay {
                shape.strokeBorder(on ? AppBackground.ink : ItemCard.border(accent), lineWidth: on ? 2 : 1)
            }
            // The press dims the chip as one picture; dimmed layer by
            // layer, the melt's photo shows through its own wash.
            .compositingGroup()
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: on)
        .task(id: url) {
            guard let url, photo == nil, let pair = await ImageStore.meltPair(url) else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { photo = pair }
        }
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(hint)
    }

    private var tint: Color { ItemCard.background(accent) }

    // MARK: Chip

    private var chipLabel: some View {
        HStack(spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 2) {
                Text(pick.shortTitle ?? pick.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppBackground.ink)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                if let kindLabel {
                    Text(kindLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppBackground.ink)
                }
            }
            .lineLimit(1)
            .padding(.trailing, 14)
        }
        .frame(minHeight: side)
        .frame(maxWidth: 300, alignment: .leading)
        .background(alignment: .leading) {
            if let photo {
                MeltLayers(sharp: photo.sharp, blurred: photo.blurred, cardBackground: tint, width: meltWidth, photoLeading: true)
                    .frame(width: meltWidth)
                    .accessibilityHidden(true)
            }
        }
        .background(tint, in: shape)
        .clipShape(shape)
    }

    /// The melt runs a little under the text, as a card's does, but is
    /// mostly washed out by the first letter so a poster's own lettering
    /// can't fight the title.
    private var meltWidth: CGFloat { side * 1.6 }

    /// The space the photo keeps clear at the leading edge: the ticket or
    /// pin when there's no photo, and the check once ticked.
    private var picture: some View {
        ZStack {
            if photo == nil {
                Image(systemName: glyph)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AppBackground.secondaryInk)
            }
            if on { check }
        }
        .frame(width: photo == nil ? side * 0.8 : side + 8, height: side)
        .accessibilityHidden(true)
    }

    private var check: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .symbolRenderingMode(.palette)
            .foregroundStyle(AppBackground.base, AppBackground.ink)
            .transition(.scale.combined(with: .opacity))
    }

    // MARK: Tile

    private var tileWidth: CGFloat { Self.tileWidth(typeSize) }

    /// Wider and taller than the shelf's tiles: the description needs the
    /// room, and the photo keeps its top half. Two fit across an iPhone,
    /// the second running off the edge.
    static let tileHeight: CGFloat = 236
    static func tileWidth(_ type: DynamicTypeSize) -> CGFloat { type.isAccessibilitySize ? 256 : 192 }

    /// The shelf's poster, in colour: the photo fills the tile and melts
    /// into the picture's own tint at the foot, where the name sits.
    private var tileLabel: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(pick.shortTitle ?? pick.title)
                .font(.display(.small))
                .foregroundStyle(AppBackground.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
            if let tileDetail {
                Text(tileDetail)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .lineLimit(1)
            }
            // What it's like, as the wide chips used to say: four lines at
            // most, sitting on the tile's foot like the name above it.
            if let about, !about.isEmpty {
                Text(about)
                    .font(.caption)
                    .foregroundStyle(AppBackground.ink.opacity(0.85))
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 3)
            }
        }
        // A soft glow in the tint behind the words, which the light wash
        // alone can't keep readable on a bright photo.
        .shadow(color: tint.opacity(0.9), radius: 8)
        .padding(12)
        .frame(width: tileWidth, alignment: .bottomLeading)
        .frame(minHeight: Self.tileHeight, maxHeight: .infinity, alignment: .bottom)
        .background {
            ZStack {
                tint
                tilePhoto
                    .frame(width: tileWidth)
                    .clipped()
                // Lighter than the shelf's: the photo is the point here, so
                // the tint only gathers under the words, and never quite
                // covers the picture.
                LinearGradient(
                    stops: [
                        .init(color: tint.opacity(0), location: 0.3),
                        .init(color: tint.opacity(0.75), location: 0.52),
                        .init(color: tint.opacity(0.92), location: 0.68),
                        .init(color: tint.opacity(0.92), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .accessibilityHidden(true)
        }
        .clipShape(shape)
        .overlay(alignment: .topLeading) {
            if on { check.padding(8).accessibilityHidden(true) }
        }
    }

    @ViewBuilder
    private var tilePhoto: some View {
        if let photo {
            Image(uiImage: photo.sharp)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            // No picture: the ticket or pin where the photo's middle would be.
            accent.opacity(0.35)
                .overlay(alignment: .top) {
                    Image(systemName: glyph)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .padding(.top, 40)
                }
        }
    }

    /// "Pitchfork Music Festival London 2026, All over London, 2–8 Nov, Festival".
    private var spoken: String {
        [pick.title, Suggestions.shared.whereText(pick), Suggestions.when(pick), kindLabel, tile ? about : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}
