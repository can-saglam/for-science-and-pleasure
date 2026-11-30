import SwiftUI

/// Your list as a pass you hold, the first thing in Settings: who's on
/// it, the city you go out in, how much you've saved and been to. The
/// stub past the perforation is the way to bring someone in. Printed in
/// the theme's ink on its own page colour, so it reads as the one solid
/// object on the sheet in every theme.
struct ListPass: View {
    let card: GroupCard
    var saved = 0
    var been = 0
    /// The group page shows the people below it, so its pass is shorter.
    var compact = false
    var inviting = false
    var hint: String? = nil
    let open: () -> Void
    /// Nil where the page has its own way to invite: the stub just counts.
    var invite: (() -> Void)? = nil
    /// Settings' first page: false until the pass has come alive once.
    /// Held by the sheet rather than the pass, so a row rebuilt on
    /// scrolling, or the page coming back from a pushed one, doesn't play
    /// it again. Nil prints the pass as it is.
    var intro: Binding<Bool>? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let stubWidth: CGFloat = 92

    /// The pass's stock and ink, shared with anything printed to match.
    static var paper: Color { AppBackground.ink.mix(with: AppBackground.accent, by: 0.18) }
    static var print: Color { AppBackground.sheet }

    private var paper: Color { Self.paper }
    private var print: Color { Self.print }
    private var soft: Color { print.opacity(0.72) }

    private var solo: Bool { card.members.count == 1 }
    private var title: String { solo ? "Your list" : card.name }
    private var city: String? { card.homeLocality.flatMap { $0.isEmpty ? nil : $0 } }
    private var canInvite: Bool { !card.isFull || card.needsPlusToGrow }
    /// The numbers counted up, the tear line drawn and the faces in.
    private var alive: Bool { reduceMotion || intro?.wrappedValue ?? true }

    /// The month the list began: its first member's.
    private var since: String? {
        guard let first = card.members.map(\.joinedAt).min() else { return nil }
        let month = first.formatted(.dateTime.month(.abbreviated))
        let year = first.formatted(.dateTime.year(.twoDigits))
        return "\(month) \u{2019}\(year)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TicketShape(stub: Self.stubWidth)
                .fill(paper)
            TicketShape.perforation(stub: Self.stubWidth)
                .trim(from: 0, to: alive ? 1 : 0)
                .stroke(print.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .animation(reduceMotion ? nil : .easeOut(duration: 1), value: alive)
            HStack(spacing: 0) {
                Button(action: open) { front }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityLabel)
                    .accessibilityHint(hint ?? (solo ? "Shows your list" : "Shows who\u{2019}s on your list"))
                stub
                    .frame(width: Self.stubWidth)
            }
        }
        .foregroundStyle(print)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            guard let intro, !intro.wrappedValue else { return }
            // A beat, so it plays as the sheet lands rather than under it.
            if !reduceMotion { try? await Task.sleep(for: .seconds(0.3)) }
            intro.wrappedValue = true
        }
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("Logo")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 14 * 5.01, height: 14)
                .foregroundStyle(soft)
                .accessibilityHidden(true)
            Text(title)
                .font(compact ? .displayBold(.sheet) : .displayBold(size: 36, relativeTo: .title))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 12)
            Label(city ?? "Set your city", systemImage: "mappin")
                .font(.subheadline)
                .foregroundStyle(soft)
                .labelStyle(TightLabel())
                .padding(.top, 4)
            if !compact {
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    stat(count(saved), "saved")
                    stat(count(been), Voice.didGo.lowercased())
                    if let since { stat(Text(since), solo ? "since" : "together since") }
                }
                .padding(.top, 18)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func stat(_ value: some View, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .font(.displayBold(.stat))
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(soft)
        }
    }

    /// A number that counts up from nothing the first time, over the
    /// space its final value takes, so the stats beside it never shift.
    private func count(_ value: Int) -> some View {
        Text(verbatim: "\(value)")
            .hidden()
            .overlay(alignment: .leading) {
                // Sized to itself: the display face's figures aren't all
                // one width, and a wider one on the way mustn't truncate.
                CountingText(value: alive ? Double(value) : 0)
                    .fixedSize()
                    .animation(
                        reduceMotion ? nil : .timingCurve(0.33, 1, 0.68, 1, duration: 0.7),
                        value: alive
                    )
            }
    }

    /// Faces, then the invite while there's room; a full list says so.
    private var stub: some View {
        VStack(spacing: 8) {
            HStack(spacing: -9) {
                ForEach(Array(card.members.prefix(4).enumerated()), id: \.element.id) { index, member in
                    Text(member.initial)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AvatarColour.initial(member.avatarColour))
                        .frame(width: 28, height: 28)
                        .background(AvatarColour.color(member.avatarColour), in: .circle)
                        .overlay(Circle().strokeBorder(paper, lineWidth: 2))
                        .scaleEffect(alive ? 1 : 0.4)
                        .opacity(alive ? 1 : 0)
                        .animation(
                            reduceMotion ? nil : Motion.settle.delay(0.15 + Double(index) * 0.12),
                            value: alive
                        )
                }
            }
            .accessibilityHidden(true)
            if canInvite, let invite {
                Button(action: invite) {
                    ZStack {
                        Label("Invite", systemImage: "plus")
                            .labelStyle(TightLabel())
                            .opacity(inviting ? 0 : 1)
                        if inviting { ProgressView().controlSize(.mini).tint(print) }
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay(Capsule().strokeBorder(print.opacity(0.45), lineWidth: 1))
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(inviting)
                .accessibilityLabel(solo ? "Invite someone" : "Invite people")
            } else {
                Text("\(card.members.count) of \(card.capacity)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(soft)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var accessibilityLabel: String {
        var parts = [title, city ?? "No city set"]
        if !compact {
            parts.append("\(saved) saved, \(been) \(Voice.didGo.lowercased())")
            if let since { parts.append("\(solo ? "since" : "together since") \(since)") }
        }
        return parts.joined(separator: ", ")
    }
}

/// A whole number drawn at every step of an animation between two
/// values: the pass's count-up, smooth where a stepped numeric
/// transition would tick.
private struct CountingText: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(verbatim: "\(Int(value.rounded()))")
    }
}

/// An icon hard by its title, for the pass's small print.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// A rounded ticket with a notch top and bottom where the stub tears off.
struct TicketShape: Shape {
    let stub: CGFloat
    var radius: CGFloat = Radius.panel
    var notch: CGFloat = 11

    func path(in rect: CGRect) -> Path {
        let x = rect.maxX - stub
        let body = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        var notches = Path()
        notches.addEllipse(in: CGRect(x: x - notch, y: rect.minY - notch, width: notch * 2, height: notch * 2))
        notches.addEllipse(in: CGRect(x: x - notch, y: rect.maxY - notch, width: notch * 2, height: notch * 2))
        return body.subtracting(notches)
    }

    /// The tear line between the notches.
    static func perforation(stub: CGFloat, notch: CGFloat = 11) -> some Shape {
        Perforation(stub: stub, notch: notch)
    }

    private struct Perforation: Shape {
        let stub: CGFloat
        let notch: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let x = rect.maxX - stub
            path.move(to: CGPoint(x: x, y: rect.minY + notch + 6))
            path.addLine(to: CGPoint(x: x, y: rect.maxY - notch - 6))
            return path
        }
    }
}

// MARK: - The look

/// Every theme as your list in miniature: a page, the wordmark and three
/// cards with a photo melting in, the first with a countdown badge. Tap
/// one and the new theme opens from it across the screen. Grouped dark,
/// mid and light, so fourteen read as three short runs.
struct ThemeGrid: View {
    /// The theme, and the tile's centre in window points for the reveal.
    let onPick: (AppTheme, CGPoint) -> Void
    @State private var themes = ThemeStore.shared

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    private static let bands: [(title: String, themes: [AppTheme])] = [
        ("Dark", AppTheme.allCases.filter { !$0.isLight && !$0.isMidTone }),
        ("Mid", AppTheme.allCases.filter(\.isMidTone)),
        ("Light", AppTheme.allCases.filter(\.isLight)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(Self.bands, id: \.title) { band in
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: band.title, spaced: false)
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(band.themes) { option in
                            ThemeTile(option: option, on: themes.current == option) { centre in
                                guard themes.current != option else { return }
                                Haptics.selection()
                                onPick(option, centre)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ThemeTile: View {
    let option: AppTheme
    let on: Bool
    let pick: (CGPoint) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The miniature's centre in the window, where the reveal starts.
    @State private var centre: CGPoint = .zero

    private static let photos = ["SampleAnish", "SampleGig", "SampleToor"]
    /// A phone screen in miniature keeps its own corner, like the bezels
    /// in onboarding; the selection ring sits 3pt outside it, concentric.
    private static let screen: CGFloat = 15

    var body: some View {
        Button { pick(centre) } label: {
            VStack(spacing: 7) {
                miniature
                    .aspectRatio(0.68, contentMode: .fit)
                    .onGeometryChange(for: CGPoint.self) { proxy in
                        let frame = proxy.frame(in: .global)
                        return CGPoint(x: frame.midX, y: frame.midY)
                    } action: { centre = $0 }
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: Self.screen + 3, style: .continuous)
                            .strokeBorder(on ? AppBackground.ink : .clear, lineWidth: 2.5)
                    )
                    .scaleEffect(on ? 1 : 0.97)
                    .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.3), value: on)
                Text(option.name)
                    .font(.caption.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? AppBackground.ink : AppBackground.secondaryInk)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var miniature: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let cardHeight = geo.size.height * 0.2
            VStack(alignment: .leading, spacing: geo.size.height * 0.045) {
                Image("Logo")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: w * 0.42, height: w * 0.084, alignment: .leading)
                    .foregroundStyle(option.ink)
                    .padding(.bottom, geo.size.height * 0.02)
                ForEach(0..<3, id: \.self) { i in
                    card(i, width: w - 14, height: cardHeight)
                }
            }
            .padding(.horizontal, 7)
            .padding(.top, geo.size.height * 0.07)
            .frame(width: w, height: geo.size.height, alignment: .topLeading)
            .background(option.base)
        }
        .clipShape(.rect(cornerRadius: Self.screen, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.screen, style: .continuous)
                .strokeBorder(AppBackground.hairline, lineWidth: 0.5)
        )
    }

    private func card(_ i: Int, width: CGFloat, height: CGFloat) -> some View {
        let fill = option.base.mix(with: option.ink, by: option.isLight ? 0.07 : 0.12)
        return ZStack(alignment: .topLeading) {
            fill
            Image(Self.photos[i])
                .resizable()
                .scaledToFill()
                .frame(width: width * 0.42, height: height)
                .clipped()
                .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
                .frame(maxWidth: .infinity, alignment: .trailing)
            VStack(alignment: .leading, spacing: height * 0.12) {
                Capsule().fill(option.ink.opacity(0.85)).frame(width: width * 0.4, height: height * 0.13)
                Capsule().fill(option.ink.opacity(0.4)).frame(width: width * 0.26, height: height * 0.1)
                if i == 0 {
                    Capsule().fill(option.accent).frame(width: width * 0.22, height: height * 0.16)
                }
            }
            .padding(.leading, width * 0.06)
            .padding(.top, height * 0.16)
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: height * 0.18, style: .continuous))
        .accessibilityHidden(true)
    }
}
