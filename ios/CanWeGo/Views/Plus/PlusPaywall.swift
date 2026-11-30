import StoreKit
import SwiftData
import SwiftUI


/// The one paywall: Settings, the My group card, a full category, a full
/// day and a full group all open it. It leads with the library itself —
/// the save they were adding on top of the ones that filled the list or
/// the day, the seats still empty — then the plans. In a group that's
/// already Plus it shows who's covering it instead.
struct PlusPaywall: View {
    var reason: PlusReason = .browsing
    /// The save that met the limit, on top of the stack. Not in the store.
    var incoming: Item?
    /// Runs once the server says the group is Plus — the capture sheet
    /// uses it to save the card it was holding.
    var onUnlocked: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Item.createdAt, order: .reverse) private var items: [Item]
    @State private var group = GroupStore.shared
    @State private var plus = PlusStore.shared
    /// Plus was already on when the sheet opened: nothing to celebrate.
    @State private var wasPlus = GroupStore.shared.card?.isPlus == true
    @State private var checkout = PlusCheckout(samples: PlusPaywall.screenshot != nil)
    @State private var legal: LegalPage?
    @State private var manage = false
    @State private var dealt = false

    /// CWG_PAYWALL (screenshot runs): sample plans when the App Store has
    /// none, and `covered` photographs the already-Plus page.
    private static let screenshot = ProcessInfo.processInfo.environment["CWG_PAYWALL"]
    private var me: UUID? { SupabaseAuth.shared.userId }

    private var isCovered: Bool {
        if let shot = Self.screenshot { return shot == "covered" }
        return group.card?.isPlus == true
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .padding(.top, 60)
                headline
                    .padding(.top, 22)
                if isCovered {
                    benefits(unlocked: true)
                        .padding(.top, 28)
                } else {
                    selling
                }
                bottomBar
                    .padding(.top, 28)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) { closeButton }
        .foregroundStyle(AppBackground.ink)
        .background { ThemeFill(color: AppBackground.sheet) }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .appColorScheme()
        .sheet(item: $legal) { LegalSheet(page: $0) }
        .manageSubscriptionsSheet(isPresented: $manage)
        .task {
            dealt = true
            await group.refresh()
            await checkout.load()
        }
        .onChange(of: group.card?.isPlus) { _, now in
            guard now == true, !wasPlus else { return }
            Haptics.success()
            if let onUnlocked {
                onUnlocked()
                dismiss()
            }
        }
    }

    // MARK: - Hero

    @ViewBuilder
    private var hero: some View {
        ZStack {
            if isCovered, let card = group.card {
                seats(card.members, empty: 0)
            } else if case .seats = reason, let card = group.card {
                seats(card.members, empty: max(0, 4 - card.members.count))
            } else if !heroCards.isEmpty {
                fan(heroCards)
            } else {
                mark
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 210)
        // A soft pool of the theme's accent for the hero to sit in. In the
        // background so its size never widens the page.
        .background {
            RadialGradient(
                colors: [AppBackground.accent.opacity(0.18), AppBackground.accent.opacity(0)],
                center: .center, startRadius: 8, endRadius: 170
            )
            .frame(width: 420, height: 320)
            .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }

    /// The saves the sheet is about, back to front: the ones filling a
    /// full category or today's adds, with the one they were adding on
    /// top; otherwise a few of the library's liveliest — photos first.
    private var heroCards: [Item] {
        let live = items.filter(CategoryCap.counts)
        let pool: [Item]
        switch reason {
        case .category(let c):
            let key = CategoryCap.key(c)
            pool = live.filter { CategoryCap.key($0.category) == key }
        case .daily:
            pool = DailyCap.today(items, me: me)
        default:
            pool = live
        }
        let others = pool.filter { $0.id != incoming?.id }
        let photographed = others.filter { $0.imageUrl != nil } + others.filter { $0.imageUrl == nil }
        let room = switch reason {
        case .category: CategoryCap.limit
        case .daily: 4
        default: 3
        }
        let behind = Array(photographed.prefix(room - (incoming == nil ? 0 : 1))).reversed()
        return behind + [incoming].compactMap(\.self)
    }

    private func fan(_ cards: [Item]) -> some View {
        CardFan(cards: cards, dealt: dealt)
    }

    /// The group as a row of seats: who's in (a star on whoever holds
    /// Plus), and the empty chairs Plus would add.
    private func seats(_ members: [GroupCard.Member], empty: Int) -> some View {
        // Fewer seats, bigger faces; four still fit across the narrowest phone.
        let size: CGFloat = switch members.count + empty {
        case ...2: 96
        case 3: 84
        default: 68
        }
        return HStack(alignment: .top, spacing: 18) {
            ForEach(members) { member in
                VStack(spacing: 8) {
                    Text(member.initial)
                        .font(.displayBold(size: size * 0.44, relativeTo: .title))
                        .foregroundStyle(AvatarColour.initial(member.avatarColour))
                        .frame(width: size, height: size)
                        .background(AvatarColour.color(member.avatarColour), in: .circle)
                        .overlay(alignment: .bottomTrailing) {
                            if member.isPlus && isCovered {
                                Image(systemName: "star.fill")
                                    .font(.system(size: size * 0.16, weight: .bold))
                                    .foregroundStyle(AppBackground.base)
                                    .frame(width: size * 0.34, height: size * 0.34)
                                    .background(AppBackground.ink, in: .circle)
                                    .overlay(Circle().strokeBorder(AppBackground.sheet, lineWidth: 2.5))
                                    .offset(x: 3, y: 3)
                            }
                        }
                        .shadow(color: .black.opacity(AppBackground.theme.isLight ? 0.10 : 0.3), radius: 10, y: 5)
                    Text(member.userId == me ? "You" : member.name)
                        .font((size > 68 ? Font.footnote : Font.caption).weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: size + 8)
                }
                .scaleEffect(dealt ? 1 : 0.6)
                .opacity(dealt ? 1 : 0)
            }
            let waiting = Self.waitingColours(after: members)
            ForEach(0..<empty, id: \.self) { i in
                VStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(AppBackground.ink.opacity(0.5))
                        .frame(width: size, height: size)
                        .background(AvatarColour.color(waiting[i % waiting.count]).opacity(0.32), in: .circle)
                    Text(i == 0 ? "A friend" : "And another")
                        .font((size > 68 ? Font.footnote : Font.caption).weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .lineLimit(1)
                        .fixedSize()
                }
                .scaleEffect(dealt ? 1 : 0.6)
                .opacity(dealt ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.3).delay(0.2 + Double(i) * 0.1), value: dealt)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.3), value: dealt)
    }

    /// An empty seat is a pale wash of a colour nobody in the group has yet.
    private static func waitingColours(after members: [GroupCard.Member]) -> [String] {
        let taken = Set(members.compactMap(\.avatarColour))
        let free = ["sky", "amber", "lilac", "rose", "teal", "mint", "coral", "plum"].filter { !taken.contains($0) }
        return free.isEmpty ? ["sky", "amber"] : free
    }

    /// An empty library has nothing to fan: the wordmark instead.
    private var mark: some View {
        VStack(spacing: 14) {
            LogoTitle(height: 56)
            Text("PLUS")
                .font(.caption.weight(.heavy))
                .tracking(3)
                .foregroundStyle(AppBackground.base)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(AppBackground.ink, in: .capsule)
        }
    }

    // MARK: - Words

    private var title: String {
        if isCovered { return "You\u{2019}ve got Plus" }
        switch reason {
        case .browsing: return "Keep everything on the list"
        case .seats: return "Bring two more along"
        case .category: return "Room for one more?"
        case .daily: return "That\u{2019}s \(Self.spelled(DailyCap.free)) for today"
        }
    }

    private var lede: String {
        if isCovered { return coveredLine }
        switch reason {
        case .browsing:
            return "Can We Go? is free to use. Plus takes the caps off, for everyone on your list."
        case .seats:
            return "Free lists are just for two. With Plus, four of you can share one."
        case .category(let c):
            return "You\u{2019}ve already got \(Self.spelled(CategoryCap.limit)) \(CategoryCap.plural(c).lowercased()) lined up, the most a free list can keep of any one kind. Plus lifts the cap for all of you."
        case .daily:
            return "You\u{2019}ve added \(Self.spelled(DailyCap.free)) things today, the most the free plan takes in a day. With Plus, you can add up to \(Self.spelled(DailyCap.plus))."
        }
    }

    /// For the subscriber: when it renews or ends, and that Apple holds the
    /// subscription, so nothing in the app can change or cancel it.
    static func appleNote(_ renewal: PlusStore.Renewal?) -> String {
        var note = ""
        if let renewal {
            let plan = renewal.yearly ? "yearly" : "monthly"
            note = renewal.renews
                ? "Your \(plan) plan renews on \(renewal.day). "
                : "Your \(plan) plan ends on \(renewal.day) and won\u{2019}t renew. "
        }
        return note + "Plus is billed through your Apple Account, so that\u{2019}s the only place to change or cancel it: open the App Store, tap your photo, then Subscriptions."
    }

    /// "four", "ten", "fifty": limits read as words in a sentence.
    static func spelled(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: "en_GB")
        return formatter.string(from: n as NSNumber) ?? "\(n)"
    }

    private var coveredLine: String {
        let holders = (group.card?.members ?? []).filter(\.isPlus)
        let mine = holders.contains { $0.userId == me }
        let others = holders.filter { $0.userId != me }.map(\.name)
        if mine && others.isEmpty { return "Your Plus covers everyone on your list." }
        if mine { return "You and \(ListFormatter.localizedString(byJoining: others)) both have Plus. You only need one for the whole list." }
        if let first = others.first, others.count == 1 {
            return "\(first) has Plus, so you have it too. Nothing to pay."
        }
        if !others.isEmpty {
            return "\(ListFormatter.localizedString(byJoining: others)) have Plus, so you have it too. Nothing to pay."
        }
        return "Your list has Plus, so you have it too. Nothing to pay."
    }

    private var headline: some View {
        VStack(spacing: 12) {
            if isCovered {
                Text("Can We Go? Plus")
                    .font(.caption.weight(.bold))
                    .tracking(1.4)
                    .textCase(.uppercase)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
            Text(title)
                .font(.displayBold(.hero))
                .lineSpacing(-4)
                .accessibilityAddTraits(.isHeader)
            Text(lede)
                .font(.subheadline)
                .foregroundStyle(AppBackground.secondaryInk)
                .lineSpacing(2)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Benefits

    private func benefits(unlocked: Bool) -> some View {
        let room = benefit(
            "sparkles", "Line up as much as you like",
            "Lists keep growing with no cap, and you can add up to \(Self.spelled(DailyCap.plus)) new things a day.", unlocked
        )
        let seats = benefit("person.3.fill", "Room for four", "Bring two more friends onto your list.", unlocked)
        return VStack(spacing: 0) {
            // The one that answers this moment goes first.
            if case .seats = reason {
                seats
                Divider().overlay(AppBackground.ink.opacity(0.08)).padding(.leading, 64)
                room
            } else {
                room
                Divider().overlay(AppBackground.ink.opacity(0.08)).padding(.leading, 64)
                seats
            }
        }
        .padding(.vertical, 6)
        .background(AppBackground.fill, in: .rect(cornerRadius: Radius.panel, style: .continuous))
    }

    private func benefit(_ icon: String, _ title: String, _ detail: String, _ unlocked: Bool) -> some View {
        HStack(spacing: 16) {
            // Wide enough for person.3.fill, the widest of the glyphs.
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if unlocked {
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(AppBackground.ink.opacity(0.7))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Selling

    @ViewBuilder
    private var selling: some View {
        benefits(unlocked: false)
            .padding(.top, 24)

        VStack(spacing: 10) {
            if checkout.plans.isEmpty {
                unavailable
            } else {
                ForEach(checkout.plans) { planTile($0) }
            }
            Text("One subscription covers your whole list.")
                .font(.footnote)
                .foregroundStyle(AppBackground.secondaryInk)
                .padding(.top, 4)
        }
        .padding(.top, 24)

        if let problem = checkout.problem {
            Label(problem, systemImage: "exclamationmark.triangle")
                .foregroundStyle(AppBackground.warning)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 20)
        }
    }

    private func planTile(_ plan: PlusPlan) -> some View {
        let isOn = checkout.chosen?.id == plan.id
        return Button {
            Haptics.selection()
            withAnimation(.snappy) { checkout.choose(plan) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(isOn ? .semibold : .regular))
                    .foregroundStyle(AppBackground.ink.opacity(isOn ? 1 : 0.35))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(plan.name).font(.headline)
                        if plan.isYearly, let saving = checkout.yearlySaving {
                            Text("\(saving)% off")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(AppBackground.base)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(AppBackground.ink, in: .capsule)
                        }
                    }
                    Text(plan.perMonth ?? "Billed every month")
                        .font(.footnote)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(plan.price)
                        .font(.headline)
                        .monospacedDigit()
                    Text("a \(plan.unit)")
                        .font(.caption)
                        .foregroundStyle(AppBackground.secondaryInk)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(
            isOn ? .regular.tint(AppBackground.ink.opacity(0.06)).interactive() : .regular.interactive(),
            in: .rect(cornerRadius: Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(AppBackground.ink.opacity(isOn ? 0.85 : 0), lineWidth: 1.5)
        )
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityLabel("\(plan.name), \(plan.price) a \(plan.unit)")
    }

    /// No plans yet: still loading, or the App Store is out of reach.
    @ViewBuilder
    private var unavailable: some View {
        if plus.productsLoaded {
            VStack(spacing: 12) {
                Label("Couldn\u{2019}t reach the App Store just now.", systemImage: "wifi.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
                Button {
                    Haptics.tap()
                    Task { await checkout.load() }
                } label: {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
            .padding(.vertical, 8)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 140)
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if isCovered {
                if plus.subscribed || Self.screenshot == "covered" {
                    Button {
                        Haptics.tap()
                        manage = true
                    } label: {
                        Text("Manage subscription").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)

                    Text(Self.appleNote(plus.renewal ?? (Self.screenshot == "covered" ? .sample : nil)))
                        .font(.footnote)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 8)
                }
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .prominentGlass()
                .controlSize(.large)
            } else {
                Button {
                    Task { await checkout.buy(with: purchase) }
                } label: {
                    ZStack {
                        Text(checkout.cta).opacity(checkout.buying ? 0 : 1)
                        if checkout.buying { ProgressView() }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .prominentGlass()
                .controlSize(.large)
                .disabled(checkout.chosen == nil || checkout.buying)

                // What's charged after the trial, legible next to the button
                // that offers the trial (App Review guideline 3.1.2).
                Text(checkout.terms)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.ink.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 4) {
                    Button(checkout.restoring ? "Restoring\u{2026}" : "Restore") {
                        Haptics.tap()
                        Task { await checkout.restore() }
                    }
                    .disabled(checkout.restoring)
                    Button("Terms") { legal = .terms }
                    Button("Privacy") { legal = .privacy }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(FooterLinkStyle())
                .foregroundStyle(AppBackground.secondaryInk)
            }
        }
    }

    private var closeButton: some View {
        Button {
            Haptics.tap()
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(AppBackground.ink)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Close")
        .padding(.top, 24)
        .padding(.trailing, 20)
    }

}

// MARK: - Card fan

/// Saves dealt into a loose stack, back to front: each card behind shows
/// its title above the next, and the last one sits on top.
struct CardFan: View {
    let cards: [Item]
    let dealt: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let seats: [(tilt: Double, x: Double, y: Double)] = [
        (-3, -20, -84), (3, 20, -38), (-1.5, -10, 8), (1, 6, 56),
    ]

    var body: some View {
        let seats = Array(Self.seats.suffix(cards.count))
        // By their tops: centred, a taller card would ride up over the
        // title of the one behind it.
        ZStack(alignment: .top) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { i, item in
                let seat = seats[i]
                ItemCard(item: item, oneLineTitle: true)
                    .frame(width: 272)
                    .allowsHitTesting(false)
                    .rotationEffect(.degrees(dealt ? seat.tilt : 0))
                    .offset(x: dealt ? seat.x : 0, y: dealt ? seat.y : 90)
                    .scaleEffect(dealt ? 1 : 0.88)
                    .opacity(dealt ? 1 : 0)
                    .shadow(color: .black.opacity(AppBackground.theme.isLight ? 0.10 : 0.35), radius: 16, y: 8)
                    .animation(
                        reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.26).delay(Double(i) * 0.1),
                        value: dealt
                    )
            }
        }
    }
}

// MARK: - Busy day

/// Plus, and today's fifty are in: no selling, just what happens to this
/// one. Closing it leaves the card as it was.
