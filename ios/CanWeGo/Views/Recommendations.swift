import SwiftUI

/// The home city's few under the add page's question (and the first-save
/// page's): things on soon and places, from the same pool as the empty
/// library tabs, in one row that scrolls sideways. On the add page a tap
/// looks it up straight away; on the first-save page (`ticked` set) each
/// chip has a tick box, and a tap ticks it to save with the rest. Nothing at all
/// without a city, or with an empty pool that isn't loading.
struct Recommendations: View {
    let city: String?
    let picks: [ParseClient.Suggestion]
    var loading = false
    /// The city's events are still being searched for.
    var finding = false
    /// The ticked picks' ids, when chips tick instead of opening.
    var ticked: Set<String>? = nil
    /// The library's look: "Trending in <city>" as a section header over
    /// wide chips that say what each pick is like.
    var trending = false
    let onPick: (ParseClient.Suggestion) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One spot for the wait and the chips, so the chips don't land below
    /// the outgoing line and jump up.
    var body: some View {
        ZStack(alignment: .topLeading) { content }
    }

    @ViewBuilder
    private var content: some View {
        if let city, !picks.isEmpty {
            // The same gap as a section header above its first card.
            VStack(alignment: .leading, spacing: trending ? 18 : 10) {
                if trending {
                    SectionHeader(title: "Trending in \(city)")
                } else {
                    Text("Or try one of these")
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                PickStrip {
                    if finding { FindingChip(city: city) }
                    ForEach(picks) { pick in
                        if let ticked {
                            tickable(pick, on: ticked.contains(pick.id))
                        } else {
                            PickChip(pick: pick, wide: trending, hint: "Looks it up and makes the card") { onPick(pick) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 10)))
        } else if loading, let city {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Looking up a few things in \(city)…")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
            .transition(.opacity)
        }
    }

    /// The first-save page's chip: the same card with a tick box in its
    /// corner, empty until it's chosen, so it reads as a choice to make
    /// rather than a thing that opens (as the same chip does on Add).
    /// The chip draws no tick of its own here; this one is the only one.
    private func tickable(_ pick: ParseClient.Suggestion, on: Bool) -> some View {
        PickChip(pick: pick, wide: trending, hint: on ? "Ticked. Tap to leave it out" : "Ticks it to save with your first saves") {
            onPick(pick)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(AppBackground.ink, lineWidth: 2)
                .opacity(on ? 1 : 0)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            TickBox(on: on)
                .padding(6)
                .allowsHitTesting(false)
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: on)
    }
}

/// A round tick box: the theme's ink ring on a soft disc of its base, so
/// it holds up over a photo and on a pale chip alike; filled with a
/// check once chosen.
private struct TickBox: View {
    let on: Bool
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 22

    var body: some View {
        ZStack {
            if on {
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(AppBackground.base, AppBackground.ink)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Circle()
                    .fill(AppBackground.base.opacity(0.55))
                    .overlay(Circle().strokeBorder(AppBackground.ink.opacity(0.75), lineWidth: 1.5))
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Item {
    /// What a recommendation already knows, for the capture drawer to
    /// show while the parser reads its page, or a first save to start from:
    /// all of it when the server stored its card.
    convenience init(suggestion: ParseClient.Suggestion) {
        self.init()
        kind = suggestion.kind
        title = suggestion.title
        category = suggestion.category
        venue = suggestion.venue
        startsOn = suggestion.startsOn
        endsOn = suggestion.endsOn
        url = suggestion.url
        imageUrl = suggestion.image
        colorHex = suggestion.color
        if let card = suggestion.card { take(card) }
    }

    /// Everything a lookup found, over whatever was there.
    func take(_ card: ParseClient.Card) {
        kind = card.kind
        title = card.title
        summary = card.summary
        venue = card.venue
        area = card.area
        address = card.address
        category = card.category
        price = card.price
        startsOn = card.starts_on
        endsOn = card.ends_on
        url = card.url ?? url
        lat = card.lat
        lng = card.lng
        // A pick's picture (and the colour read from it) stays when the
        // page gave none.
        if card.image_url != nil || imageUrl == nil {
            colorHex = card.color
            imageUrl = card.image_url
        }
        source = card.source
        placeId = card.place_id
        showings = card.showings ?? []
    }
}
