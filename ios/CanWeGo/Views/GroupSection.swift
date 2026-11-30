import SwiftData
import SwiftUI

/// A Settings row's glyph: quiet, one width, so the titles line up.
struct SettingsIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.body)
            .foregroundStyle(AppBackground.secondaryInk)
            .frame(width: 28)
            .padding(.trailing, 4)
            .accessibilityHidden(true)
    }
}

/// One Settings row: just the words. Destructive rows say so in the
/// theme's legible red rather than the system's, which melts into some
/// pages.
struct SettingsRow: View {
    let title: String
    /// A second, quieter line under the title.
    var subtitle: String? = nil
    var destructive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .foregroundStyle(destructive ? AppBackground.destructive : AppBackground.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
        }
    }
}

/// A Settings section's name: in the ink, sentence case, a step above
/// the system's small caps.
struct SettingsSectionHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppBackground.ink)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// What the list page's rows can open — alerts, the invite sheet, the leave
/// confirm — and the actions behind them. Sheets and the "you've left"
/// alert hang off the Settings list (always in the hierarchy). The leave
/// dialog itself lives on the Leave row so iOS 26 anchors the popover there.
@Observable
@MainActor
final class GroupUI {
    var invite: GroupStore.InviteResult?
    var inviting = false
    /// The group is full for its tier; the invite row opens the upsell.
    var showPlus = false
    var showJoin = false
    var editingHome = false
    var renaming = false
    var draftName = ""
    var savingName = false
    var confirmLeave = false
    var leaving = false
    var left: (result: GroupStore.LeaveResult, landed: Bool)?
    /// The last thing that went wrong, shown under the section.
    var note: String?

    private let group = GroupStore.shared

    func run(_ work: () async throws -> Void) async {
        note = nil
        do {
            try await work()
            Haptics.success()
        } catch {
            note = (error as? MembershipError)?.message ?? SyncProblem(error).message
        }
    }

    /// The one invite action, from the seat on the card or the row on the
    /// group page. With room: a live code is reused (codes are multi-use
    /// and last a week) or a fresh one minted; the code itself lives in the
    /// sheet. Full for the free tier: the way to Plus.
    func startInvite(for card: GroupCard) {
        if card.needsPlusToGrow {
            showPlus = true
        } else if let pending = card.invites.first {
            invite = .init(code: pending.formatted, expiresAt: pending.expiresAt, message: nil)
        } else {
            Task { await makeInvite() }
        }
    }

    func makeInvite() async {
        inviting = true
        defer { inviting = false }
        await run {
            let fresh = try await group.invite()
            invite = fresh
        }
    }

    func saveName() async {
        savingName = true
        defer { savingName = false }
        note = nil
        if let problem = await MembersStore.shared.setDisplayName(draftName) {
            note = problem
            return
        }
        Haptics.success()
        await group.refresh()
    }

    func leave(keepCopy: Bool, context: ModelContext) async {
        leaving = true
        defer { leaving = false }
        await run {
            // Edits made on this phone must reach the server while this
            // account can still write to the group; afterwards the rows
            // would be refused and lost.
            guard await SupabaseSync.flush(context: context) else {
                throw MembershipError(message: "Couldn\u{2019}t sync your latest edits. Try again once you\u{2019}re back online.")
            }
            let result = try await group.leave(keepCopy: keepCopy)
            // The local library is the old group's: replace it before the
            // list behind this sheet can show a single stale card.
            let landed = await SupabaseSync.replaceLibrary(context: context)
            left = (result, landed)
        }
    }
}

/// The list page in Settings: the pass, who's on it and since when, room
/// for more, and the way out. A list has no name of its own — it's called
/// after its members everywhere — so the people *are* the list.
/// Every action goes through `GroupStore`, which asks the
/// `group-membership` function and shows whatever it answers.
struct GroupSection: View {
    @Bindable var ui: GroupUI
    @State private var group = GroupStore.shared
    @State private var confirmJoinOther = false
    @Environment(\.modelContext) private var context

    private var me: UUID? { SupabaseAuth.shared.userId }

    var body: some View {
        if SupabaseAuth.shared.signedIn {
            Group {
                if let card = group.card?.forScreenshots {
                    sections(card)
                } else if group.loaded {
                    Section {
                        GroupLoadFailed()
                    }
                    .listRowBackground(SettingsView.rowBackground)
                } else {
                    Section {
                        LabeledContent { ProgressView() } label: {
                            SettingsRow(title: "Loading…")
                        }
                    }
                    .listRowBackground(SettingsView.rowBackground)
                }
            }
            .disabled(ui.leaving)
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func sections(_ card: GroupCard) -> some View {
        Section {
            ListPass(card: card, compact: true, hint: "Changes the city you go out in") {
                Haptics.tap()
                ui.editingHome = true
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))

        Section {
            ForEach(card.members) { member in
                memberRow(member)
            }
        }
        .listRowBackground(SettingsView.rowBackground)

        if !card.isFull || card.needsPlusToGrow {
            Section {
                inviteCard(card)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        }

        Section {
            homeRow(card)
            Button {
                Haptics.tap()
                // Sharing already: say what joining costs before the code,
                // not after it.
                if card.members.count > 1 {
                    confirmJoinOther = true
                } else {
                    ui.showJoin = true
                }
            } label: {
                SettingsRow(title: card.members.count == 1 ? "Join someone\u{2019}s list" : "Join another list")
            }
            .accessibilityHint("Enter an invite code")
            .alert("One list at a time", isPresented: $confirmJoinOther) {
                Button("Stay here", role: .cancel) {}
                Button("Continue") { ui.showJoin = true }
            } message: {
                Text("Joining another list means leaving \(card.name). They keep all the saves, and you can take a copy with you.")
            }
        } footer: {
            footer
        }
        .listRowBackground(SettingsView.rowBackground)

        if card.members.count > 1 {
            Section {
                leaveRow(card)
            }
            .listRowBackground(SettingsView.rowBackground)
        }
    }

    /// The empty seats as one dashed card, there until the list is full.
    private func inviteCard(_ card: GroupCard) -> some View {
        let pending = card.invites.first
        return Button {
            Haptics.tap()
            ui.startInvite(for: card)
        } label: {
            HStack(spacing: 14) {
                EmptySeat(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.members.count == 1 ? "Invite someone" : "Bring someone in")
                        .fontWeight(.semibold)
                        .foregroundStyle(AppBackground.ink)
                    Text(inviteLine(card, pending: pending))
                        .font(.footnote)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if ui.inviting {
                    ProgressView()
                } else {
                    chevron
                }
            }
            .padding(16)
            // Inside the row's own rounded mask, or its corners get cut.
            .overlay(
                RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                    .strokeBorder(AppBackground.ink.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            )
            .padding(2)
            .contentShape(.rect(cornerRadius: Radius.panel, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(ui.inviting)
        .accessibilityElement(children: .combine)
        .accessibilityHint(card.needsPlusToGrow ? "Opens Plus, which adds two more seats"
            : pending == nil ? "Creates an invite code to share" : "Shows your invite code")
        .swipeActions(edge: .trailing) {
            if let pending, !card.needsPlusToGrow {
                Button("Cancel invite", role: .destructive) {
                    Task { await ui.run { try await group.revoke(pending.code) } }
                }
            }
        }
        .contextMenu {
            if let pending, !card.needsPlusToGrow {
                Button("Cancel invite", systemImage: "xmark.circle", role: .destructive) {
                    Task { await ui.run { try await group.revoke(pending.code) } }
                }
            }
        }
    }

    private func inviteLine(_ card: GroupCard, pending: GroupCard.Invite?) -> String {
        if card.needsPlusToGrow { return "Plus makes room for two more." }
        if let pending {
            return "Your invite is open until \(pending.expiresAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))."
        }
        let left = card.capacity - card.members.count
        let places = ["One place", "Two places", "Three places"][max(0, min(left, 3) - 1)]
        return "\(places) left. They see and edit everything."
    }

    /// The city the list goes out in: what picks are for and where the
    /// map opens.
    private func homeRow(_ card: GroupCard) -> some View {
        let home = card.homeLocality.flatMap { $0.isEmpty ? nil : $0 }
        return Button {
            Haptics.tap()
            ui.editingHome = true
        } label: {
            HStack {
                SettingsRow(title: "We go out in")
                Spacer(minLength: 8)
                Text(home ?? "Not set")
                    .foregroundStyle(AppBackground.secondaryInk)
                    .lineLimit(1)
                chevron
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes the city your picks and map use")
    }

    private func leaveRow(_ card: GroupCard) -> some View {
        Button(role: .destructive) {
            Haptics.tap()
            ui.confirmLeave = true
        } label: {
            HStack {
                SettingsRow(title: "Leave this list", destructive: true)
                Spacer()
                if ui.leaving { ProgressView() }
            }
        }
        // On the button, not the list — iOS 26 parks a list-level
        // confirmation dialog at the top of the section.
        .confirmationDialog(
            "Keep a copy of the list\u{2019}s saves?",
            isPresented: $ui.confirmLeave,
            titleVisibility: .visible
        ) {
            Button("Leave and keep a copy", role: .destructive) {
                Task { await ui.leave(keepCopy: true, context: context) }
            }
            Button("Leave with an empty list", role: .destructive) {
                Task { await ui.leave(keepCopy: false, context: context) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(leaveMessage(for: card))
        }
    }

    private func leaveMessage(for card: GroupCard) -> String {
        var lines = ["You\u{2019}ll get a list of your own. \(card.name) keeps everything either way."]
        if let mine = card.member(me), mine.isPlus,
           !card.members.contains(where: { $0.isPlus && $0.userId != me }) {
            lines.append("You\u{2019}re the only one with Plus. The list loses it when you go.")
        }
        return lines.joined(separator: "\n\n")
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppBackground.tertiaryInk)
            .accessibilityHidden(true)
    }

    /// Your own row renames you; everyone else's only shows.
    @ViewBuilder
    private func memberRow(_ member: GroupCard.Member) -> some View {
        if member.userId == me {
            Button {
                Haptics.tap()
                ui.draftName = member.displayName ?? ""
                ui.renaming = true
            } label: {
                HStack {
                    memberLabel(member, isMe: true)
                    if ui.savingName { ProgressView() } else { chevron }
                }
            }
            .disabled(ui.savingName)
            .accessibilityHint("Changes your name")
        } else {
            // The hidden chevron keeps Plus badges in one column with yours.
            HStack {
                memberLabel(member, isMe: false)
                chevron.hidden()
            }
        }
    }

    private func memberLabel(_ member: GroupCard.Member, isMe: Bool) -> some View {
        HStack(spacing: 12) {
            Text(member.initial)
                .font(.subheadline.weight(.bold))
                // Per-swatch ink, the same as Join: white on the deep
                // swatches, black on the light ones.
                .foregroundStyle(AvatarColour.initial(member.avatarColour))
                .frame(width: 36, height: 36)
                .background(AvatarColour.color(member.avatarColour), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(member.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isMe {
                        Text("you")
                            .font(.caption)
                            .foregroundStyle(AppBackground.secondaryInk)
                    }
                }
                Text("Since \(member.joinedAt.formatted(.dateTime.month(.wide).year()))")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
            Spacer()
            if member.isPlus {
                Text("Plus")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AppBackground.accent.opacity(0.25), in: .capsule)
                    .accessibilityLabel("Has Plus")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(member.name)\(isMe ? ", you" : ""), since \(member.joinedAt.formatted(.dateTime.month(.wide).year()))\(member.isPlus ? ", has Plus" : "")")
    }

    // MARK: - Copy

    private var footer: some View {
        Group {
            if let note = ui.note {
                Text(note).foregroundStyle(AppBackground.warning)
            } else if let card = group.card?.forScreenshots, card.members.count == 1 {
                Text("Invite someone to share your list. You both see and edit everything.")
            } else if let card = group.card?.forScreenshots, card.isFull, !card.needsPlusToGrow {
                Text("Everyone here shares one list. A list holds up to four people.")
            } else {
                Text("Everyone here shares one list. Anyone can invite. You can leave, but you can\u{2019}t remove anyone.")
            }
        }
        .font(.footnote)
        .foregroundStyle(AppBackground.secondaryInk)
    }
}

/// The first load failed with nothing cached. About the group card's
/// height, so Settings doesn't jump when the group arrives.
struct GroupLoadFailed: View {
    @State private var retrying = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2)
                .foregroundStyle(AppBackground.secondaryInk)
                .accessibilityHidden(true)
            Text("Couldn\u{2019}t load your list")
                .font(.headline)
                .foregroundStyle(AppBackground.ink)
            Text("Check your connection, then try again.")
                .font(.footnote)
                .foregroundStyle(AppBackground.secondaryInk)
                .multilineTextAlignment(.center)
            Button {
                Haptics.tap()
                Task {
                    retrying = true
                    _ = await GroupStore.shared.refresh()
                    retrying = false
                }
            } label: {
                ZStack {
                    Text("Try again").opacity(retrying ? 0 : 1)
                    if retrying { ProgressView() }
                }
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(retrying)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .padding(.vertical, 6)
    }
}

/// A seat waiting for someone: a dashed ring with a plus.
struct EmptySeat: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "plus")
            .font(.footnote.weight(.bold))
            .foregroundStyle(AppBackground.ink.opacity(0.8))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(AppBackground.tertiaryInk, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
            .accessibilityHidden(true)
    }
}

/// Sheets and the "you've left" alert. Applied to the Settings list,
/// which is always in the hierarchy while Settings is up.
struct GroupPresentations: ViewModifier {
    @Bindable var ui: GroupUI
    @State private var group = GroupStore.shared

    private var card: GroupCard? { group.card?.forScreenshots }

    func body(content: Content) -> some View {
        content
            .task { await group.refresh() }
            .sheet(item: $ui.invite) { InviteSheet(invite: $0, groupName: card?.name ?? "Your list") }
            .sheet(isPresented: $ui.showPlus) { PlusPaywall(reason: .seats) }
            .sheet(isPresented: $ui.showJoin) { JoinSheet() }
            .sheet(isPresented: $ui.editingHome) { HomeCitySheet() }
            .alert("Your name", isPresented: $ui.renaming) {
                TextField("Name", text: $ui.draftName)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                Button("Save") { Task { await ui.saveName() } }
                    .disabled(ui.draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Everyone on your list sees this on the saves you add.")
            }
            // CWG_SETTINGS=city is only set by automated test runs.
            .task {
                if ProcessInfo.processInfo.environment["CWG_SETTINGS"] == "city" {
                    try? await Task.sleep(for: .seconds(1.5))
                    ui.editingHome = true
                }
            }
            .alert(
                "You\u{2019}ve left \(ui.left?.result.formerGroupName ?? "the list")",
                isPresented: Binding(get: { ui.left != nil }, set: { if !$0 { ui.left = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(leftMessage)
            }
    }

    private var leftMessage: String {
        guard let left = ui.left else { return "" }
        if !left.landed {
            return "Your new list will fill in once you\u{2019}re back online."
        }
        return left.result.copied > 0
            ? "Your new list has a copy of everything from the old one."
            : "Your new list starts empty."
    }
}

/// The code, big enough to read across a table, with share and copy.
struct InviteSheet: View {
    /// The code is read aloud and typed in elsewhere: it grows with the text size.
    @ScaledMetric(relativeTo: .largeTitle) private var codeSize: CGFloat = 48

    let invite: GroupStore.InviteResult
    let groupName: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var message: String {
        invite.message ?? "Join me on Can We Go? \(GroupStore.inviteLink(invite.code))"
    }

    var body: some View {
        NavigationStack {
            // Scrolls: a plain stack taller than the sheet gets centred,
            // and takes the title up past the sheet's top edge.
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        Text(invite.code)
                            .font(.system(size: codeSize, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .kerning(2)
                            .textSelection(.enabled)
                            .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")
                        Text("Valid until \(invite.expiresAt.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                            .font(.footnote)
                            .foregroundStyle(AppBackground.secondaryInk)
                    }
                    VStack(spacing: 12) {
                        ShareLink(item: message) {
                            Label("Share invite", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .prominentGlass()
                        .controlSize(.large)
                        Button {
                            UIPasteboard.general.url = URL(string: GroupStore.inviteLink(invite.code))
                            Haptics.success()
                            withAnimation(.snappy) { copied = true }
                        } label: {
                            Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "link")
                                .frame(maxWidth: .infinity)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                    Text("Anyone with this link or code can join until it expires or you cancel it. Their saves come with them.")
                        .font(.footnote)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .appBackground(AppBackground.sheet)
            .sheetTitle(groupName) {
                dismiss()
            }
        }
        .presentationDetents([.fraction(0.55), .large])
        .presentationDragIndicator(.visible)
        .appColorScheme()
    }
}
