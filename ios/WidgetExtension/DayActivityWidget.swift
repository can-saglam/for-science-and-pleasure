import ActivityKit
import SwiftUI
import WidgetKit

/// A save on the day its reminder goes off, on the Lock Screen and in the
/// Dynamic Island for up to eight hours. Started and ended by
/// `send-reminders`; a tap anywhere opens the save.
///
/// Mirror of the app's `DayActivityAttributes`, and of the payload
/// `send-reminders` builds (`_shared/live_activity.ts`): the type name and
/// every field are the contract. Plain types only, since APNs payloads are
/// decoded with the default strategies.
struct DayActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "Last day", "Opens tomorrow", "Today".
        var label: String
        /// The venue's hours today, when it has some: "Open until 18:00",
        /// "Closed today". Absent from pushes before build 93.
        var hours: String?
    }

    var itemID: String
    var title: String
    var place: String?
    var colorHex: String?
    var imageURL: String?
    var kind: String
    /// The reminder day, yyyy-MM-dd on the home clock.
    var day: String
    /// When it leaves the Lock Screen, in seconds since 1970.
    var endsAt: Double
}

/// The photo the app parks for a running activity (`LiveDay.park`),
/// decoded small: Live Activities render under a tight memory ceiling.
enum LivePhoto {
    static func load(_ itemID: String, maxSide: CGFloat = 450) -> UIImage? {
        guard let url = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: Snapshot.groupID)?
            .appending(path: "Live/\(itemID.lowercased()).jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxSide,
                  kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct DayActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DayActivityAttributes.self) { context in
            let look = DayLook(context.attributes)
            DayActivityView(context: context, look: look)
                .activityBackgroundTint(look.card)
                .activitySystemActionForegroundColor(look.ink)
                .widgetURL(look.link)
        } dynamicIsland: { context in
            let look = DayLook(context.attributes)
            return DynamicIsland {
                // The label and today's hours flank the camera; the save
                // itself sits below as a small copy of its list card.
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.label)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(look.islandAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.leading, 12)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let hours = context.state.hours {
                        Text(hours)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DayLook.isClosedLine(hours) ? look.islandAccent : .white.opacity(0.6))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.trailing, 10)
                            .padding(.top, 5)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandCard(look: look, title: context.attributes.title, place: context.attributes.place)
                        .padding(.top, 6)
                }
            } compactLeading: {
                Thumb(look: look, side: 24, corner: 6)
            } compactTrailing: {
                Text(DayLook.compactLabel(context.state.label))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(look.islandAccent)
                    .lineLimit(1)
                    .frame(maxWidth: 76)
                    .minimumScaleFactor(0.7)
            } minimal: {
                Thumb(look: look, side: 24, corner: 12)
            }
            .contentMargins(.all, 8, for: .expanded)
            .widgetURL(look.link)
            .keylineTint(look.islandAccent)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// Colours and the photo for one activity, worked out once per render.
/// The card follows the app theme the way `ItemCard` does: the theme's
/// paper folded toward the save's colour, then lifted.
struct DayLook {
    let attributes: DayActivityAttributes
    let theme: ThemeSnapshot
    let accent: Color
    let photo: UIImage?

    init(_ attributes: DayActivityAttributes) {
        self.attributes = attributes
        theme = ThemeSnapshot.load()
        accent = attributes.colorHex.flatMap(Color.fromHex) ?? Color(red: 0.55, green: 0.5, blue: 0.4)
        photo = LivePhoto.load(attributes.itemID)
    }

    var card: Color {
        theme.paper
            .mix(with: accent, by: theme.isLight ? 0.16 : 0.32)
            .mix(with: theme.isLight ? .black : theme.ink, by: theme.isLight ? 0.05 : 0.06)
    }

    var ink: Color { theme.ink }

    /// The Dynamic Island is always black: the save's colour, lifted, and
    /// lifted further the darker it starts, so a near-black save's label
    /// still reads.
    var islandAccent: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(accent).getRed(&r, green: &g, blue: &b, alpha: nil)
        return accent.mix(with: .white, by: max(0.4, 0.75 - (r + g + b) / 3))
    }

    /// The island's card, whatever the app theme: the save's colour folded
    /// into a dark grey, so even a near-black colour stands off the black
    /// frame around it.
    var islandCard: Color { Color(red: 0.11, green: 0.11, blue: 0.118).mix(with: accent, by: 0.4) }

    var glyph: String { attributes.kind == "place" ? "mappin.and.ellipse" : "ticket.fill" }

    /// "Closed today", "Temporarily closed": worth the eye before setting off.
    static func isClosedLine(_ hours: String) -> Bool {
        hours.hasPrefix("Closed") || hours == "Temporarily closed"
    }

    /// The compact island's trailing slot fits about ten characters, so
    /// the server's labels lose their lead-in there: "Closes in 5 days"
    /// is "5 days", "On until 10 Jan" is "10 Jan", "Going 17:00" is
    /// "17:00". Short ones ("Last day", "Today") pass through.
    static func compactLabel(_ label: String) -> String {
        switch label {
        case "Opens tomorrow", "Closes tomorrow": return "Tomorrow"
        case "Planned for today": return "Today"
        default: break
        }
        for lead in ["Closes in ", "Opens in ", "On until ", "Going at ", "Going "] where label.hasPrefix(lead) {
            return String(label.dropFirst(lead.count))
        }
        return label
    }

    var link: URL {
        URL(string: "canwego://item/\(attributes.itemID)") ?? URL(string: "canwego://")!
    }
}

struct DayActivityView: View {
    let context: ActivityViewContext<DayActivityAttributes>
    let look: DayLook
    @Environment(\.activityFamily) private var family
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        switch family {
        case .small: small
        default: card
        }
    }

    /// Lock Screen and banner: the list card, photo melting in from the
    /// right.
    private var card: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(context.attributes.title)
                .font(.custom("PPNeueGstaad-CondensedRegular", size: 24, relativeTo: .title3))
                .foregroundStyle(look.ink)
                .lineLimit(2)
            if let place = context.attributes.place {
                Text(place)
                    .font(.subheadline)
                    .foregroundStyle(look.ink.opacity(0.65))
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                label
                if let hours = context.state.hours {
                    Text(hours)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DayLook.isClosedLine(hours)
                            ? Color.red.mix(with: look.ink, by: 0.55)
                            : look.ink.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .padding(.trailing, look.photo == nil ? 0 : 84)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            if let photo = look.photo {
                Melt(photo: photo, card: look.card, ink: look.ink, isLight: look.theme.isLight)
            }
        }
    }

    /// Today-only days wear the cards' rose badge; the rest read as a
    /// quiet caption.
    private var urgent: Bool {
        ["Last day", "On today", "Opens today"].contains(context.state.label)
    }

    @ViewBuilder
    private var label: some View {
        if urgent {
            Text(context.state.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.red.mix(with: look.ink, by: 0.65))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.red.mix(with: look.card, by: 0.55), in: .capsule)
        } else {
            Text(context.state.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(look.ink.opacity(0.65))
        }
    }

    /// Apple Watch Smart Stack and CarPlay: the photo as a poster, fading
    /// into the card colour under the title. The photo is decoded smaller
    /// than the Lock Screen's: the watch drew that one as an empty square.
    /// Dimmed with the wrist down.
    private var small: some View {
        let photo = LivePhoto.load(context.attributes.itemID, maxSide: 300)
        return VStack(alignment: .leading, spacing: 2) {
            Text(context.attributes.title)
                .font(.custom("PPNeueGstaad-CondensedRegular", size: 19, relativeTo: .headline))
                .foregroundStyle(look.ink)
                .lineLimit(2)
            if let line = smallLine {
                Text(line)
                    .font(.caption2)
                    .foregroundStyle(context.state.hours.map(DayLook.isClosedLine) == true
                        ? Color.red.mix(with: look.ink, by: 0.55)
                        : look.ink.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .overlay(alignment: .topLeading) { smallBadge }
        .padding(8)
        .background {
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
                    .opacity(luminanceReduced ? 0.4 : 1)
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: look.card.opacity(0), location: 0.1),
                                .init(color: look.card.opacity(0.6), location: 0.45),
                                .init(color: look.card, location: 0.88),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
            }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
    }

    /// Today's hours, or the venue without its area when there are none:
    /// on the wrist there's room for one line, and on the day the hours
    /// are what decide the trip.
    private var smallLine: String? {
        context.state.hours ?? context.attributes.place?.components(separatedBy: " · ").first
    }

    /// Sits on the photo, so every label gets a capsule: rose for the
    /// today-only days, the card colour for the rest.
    private var smallBadge: some View {
        Text(context.state.label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(urgent ? Color.red.mix(with: look.ink, by: 0.65) : look.ink)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(urgent ? Color.red.mix(with: look.card, by: 0.55) : look.card.opacity(0.85), in: .capsule)
    }
}

/// The card's photo melt: a multiply pass pulling bright posters toward the
/// card colour and an eased wash of the card on top, the whole strip then
/// fading in from the left. Same stops as `ItemCard`'s `MeltImage`, minus
/// the blurred underlay. The fade is on the strip, not just the photo: the
/// system draws `activityBackgroundTint` its own way, so any card colour
/// painted here at full strength shows as an edge against it.
private struct Melt: View {
    let photo: UIImage
    let card: Color
    let ink: Color
    let isLight: Bool

    var body: some View {
        ZStack {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: 150)
                .clipped()
            LinearGradient(
                stops: [
                    .init(color: card, location: 0),
                    .init(color: card.mix(with: ink, by: isLight ? 0.06 : 0.5), location: 0.45),
                    .init(color: isLight ? card : .white, location: 0.95),
                ],
                startPoint: .leading, endPoint: .trailing
            )
            .blendMode(.multiply)
            LinearGradient(
                stops: [
                    .init(color: card, location: 0),
                    .init(color: card.opacity(0.95), location: 0.15),
                    .init(color: card.opacity(0.75), location: 0.3),
                    .init(color: card.opacity(0.45), location: 0.45),
                    .init(color: card.opacity(0.18), location: 0.6),
                    .init(color: card.opacity(0.05), location: 0.75),
                    .init(color: card.opacity(0), location: 0.9),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .compositingGroup()
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.15),
                    .init(color: .black.opacity(0.12), location: 0.3),
                    .init(color: .black.opacity(0.4), location: 0.45),
                    .init(color: .black.opacity(0.75), location: 0.62),
                    .init(color: .black, location: 0.8),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        )
        .frame(width: 150)
        .frame(maxHeight: .infinity)
        .clipped()
    }
}

/// The expanded island's save: the list card in small, title and place on
/// the save's colour with the photo melting in from the right.
private struct IslandCard: View {
    let look: DayLook
    let title: String
    let place: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.custom("PPNeueGstaad-CondensedRegular", size: 24, relativeTo: .title3))
                .foregroundStyle(.white)
                .lineLimit(2)
            if let place {
                Text(place)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .padding(.trailing, look.photo == nil ? 0 : 84)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            if let photo = look.photo {
                Melt(photo: photo, card: look.islandCard, ink: .white, isLight: false)
            }
        }
        .background(look.islandCard)
        .clipShape(.rect(cornerRadius: 32, style: .continuous))
    }
}

/// The photo as a small rounded square, or the save's glyph without one.
private struct Thumb: View {
    let look: DayLook
    let side: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let photo = look.photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: look.glyph)
                    .font(.system(size: side * 0.5, weight: .semibold))
                    .foregroundStyle(look.islandAccent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(look.accent.opacity(0.25))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}
