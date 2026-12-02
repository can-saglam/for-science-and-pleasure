import SwiftData
import SwiftUI

/// The plans whose day has gone by, asked about one after another.
struct PlanFollowUp: Identifiable {
    let id = UUID()
    var items: [Item]

    private static let laterKey = "cwg.planFollowUp.later"

    /// Not put off today: swiping the question away means "later", and
    /// later is another day, not the next time the list refreshes.
    static var due: Bool {
        guard let day = UserDefaults.standard.string(forKey: laterKey) else { return true }
        return day != DayString.today()
    }

    static func later() {
        UserDefaults.standard.set(DayString.today(), forKey: laterKey)
    }
}

/// The morning after a plan: did you make it? Any answer clears the plan,
/// and that syncs, so the group is asked once. "We went" ("I went" alone) marks an event
/// done; a place asks Again? first (one already answered just loses the
/// plan); "Not this
/// time" offers another day while one is left. Swiping it away answers
/// nothing: the plan stays, and it asks again another day.
struct PlanFollowUpSheet: View {
    let items: [Item]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var index = 0
    @State private var askingAgain = false
    /// A place you went to, asked whether it's one to keep.
    @State private var askingRotation = false
    @State private var replanning: Item?
    /// The picker saved a new day; move on once it has closed.
    @State private var replanned = false
    /// Answered, so leaving doesn't answer them again.
    @State private var answered: Set<UUID> = []
    /// The sheet fits its question.
    @State private var height: CGFloat = 320

    private var current: Item? {
        index < items.count ? items[index] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let item = current {
                if askingRotation {
                    rotation(item)
                } else if askingAgain {
                    anotherDay(item)
                } else {
                    question(item)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { ThemeFill(color: AppBackground.sheet) }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppBackground.sheet)
        .sheet(item: $replanning, onDismiss: {
            if replanned {
                replanned = false
                next()
            }
        }) { item in
            PlanSheet(item: item) {
                answered.insert(item.id)
                replanned = true
            }
        }
        .onDisappear {
            // Swiped away with something unanswered: decide later. Closed
            // because the library is being replaced isn't putting it off.
            guard !GroupStore.shared.libraryIsForeign else { return }
            // They went; only Again? is left unanswered. It's been.
            if askingRotation, let item = current, item.modelContext != nil, !item.isDone {
                item.markDone()
                item.clearPlan()
                context.saveOrReport()
                UndoBin.shared.stashDone(item)
            }
            if let item = current, !answered.contains(item.id) { PlanFollowUp.later() }
        }
    }

    // MARK: - Steps

    private func question(_ item: Item) -> some View {
        step(item, title: "Did you make it to \(item.title)?", detail: whenLine(item)) {
            HStack(spacing: 10) {
                Button {
                    wentThere(item)
                } label: {
                    Label(Voice.went, systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.onProminent)
                        .frame(maxWidth: .infinity)
                }
                .prominentGlass()

                Button {
                    notThisTime(item)
                } label: {
                    Text("Not this time")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.ink)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func anotherDay(_ item: Item) -> some View {
        step(item, title: "Another day?", detail: stillOn(item)) {
            VStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    replanning = item
                } label: {
                    Label("Pick another day", systemImage: "calendar.badge.clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.onProminent)
                        .frame(maxWidth: .infinity)
                }
                .prominentGlass()

                Button {
                    Haptics.tap()
                    answered.insert(item.id)
                    clear(item)
                    next()
                } label: {
                    Text("Keep it in the list")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppBackground.ink)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
        .overlay(alignment: .topLeading) {
            Button {
                Haptics.tap()
                withAnimation(.snappy) { askingAgain = false }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .foregroundStyle(AppBackground.ink)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Back")
            .padding(16)
        }
    }

    /// A place they made it to, and haven't said yet whether it's ours.
    private func rotation(_ item: Item) -> some View {
        step(item, title: "Again?", detail: item.title) {
            AgainChoices(
                keep: { settlePlace(item) { $0.keepInRotation() } },
                once: { settlePlace(item) { $0.onceWasEnough() } }
            )
        }
    }

    /// Laid out like the details: the photo with the heading on its foot
    /// (or the item's color washing in when there's none), then the answers.
    private func step(
        _ item: Item, title: String, detail: String?,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        let heading = VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.displayBold(.sheet))
                .fixedSize(horizontal: false, vertical: true)
            if let detail {
                Text(detail)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppBackground.secondaryInk)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        // Where they are among several, for VoiceOver only.
        .accessibilityValue(items.count > 1 ? "\(index + 1) of \(items.count)" : "")

        return VStack(alignment: .leading, spacing: 0) {
            if let url = item.imageUrl.flatMap(URL.init(string:)) {
                // At accessibility sizes the question can outgrow the melt,
                // so it moves below the picture.
                if typeSize.isAccessibilitySize {
                    HeroPhoto(url: url, placeholder: item.accentColor)
                        .accessibilityHidden(true)
                    heading
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 6)
                } else {
                    HeroPhoto(url: url, placeholder: item.accentColor)
                        .accessibilityHidden(true)
                        .overlay(alignment: .bottomLeading) {
                            heading
                                .padding(.horizontal, 20)
                                .padding(.bottom, 6)
                        }
                }
            } else {
                heading
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 40)
                    .background(alignment: .top) {
                        LinearGradient(
                            colors: [item.accentColor.opacity(0.22), item.accentColor.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 260)
                    }
            }
            actions()
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)
        }
        .transition(.opacity)
    }

    /// "Yesterday at 17:00 · Hayward Gallery", "Saturday · Hayward Gallery".
    private func whenLine(_ item: Item) -> String? {
        guard let day = item.planOn else { return nil }
        var when = (DayString.daysFromToday(day) ?? 0) == -1
            ? "Yesterday"
            : DayString.text(day, .dateTime.weekday(.wide)) ?? day
        if let time = item.planTime { when += " at \(OpeningHours.time(time))" }
        let place = item.isPlace ? nil : item.venue
        return [when, place].compactMap(\.self).joined(separator: " · ")
    }

    /// "It's on until 30 Oct." for an event that's still running.
    private func stillOn(_ item: Item) -> String? {
        guard item.isEvent, let ends = item.endsOn, let text = DayString.text(ends) else { return nil }
        return "It\u{2019}s on until \(text)."
    }

    // MARK: - Answers

    private func wentThere(_ item: Item) {
        Haptics.success()
        answered.insert(item.id)
        if item.isEvent {
            // Done first: the went day is read from the plan.
            item.markDone()
            item.clearPlan()
            context.saveOrReport()
            UndoBin.shared.stashDone(item)
        } else if item.keep != nil {
            // Already answered Again?, or kept before anyone went: no
            // question. A first visit still counts as been.
            let first = !item.isDone
            if first { item.markDone() }
            item.clearPlan()
            item.updatedAt = .now
            context.saveOrReport()
            if first { UndoBin.shared.stashDone(item) }
        } else {
            withAnimation(.snappy) { askingRotation = true }
            return
        }
        next()
    }

    /// Went to a place, then answered Again?: it's been, and the plan's done.
    private func settlePlace(_ item: Item, _ answer: (Item) -> Void) {
        item.markDone()
        item.clearPlan()
        answer(item)
        UndoBin.shared.stashDone(item)
        next()
    }

    /// The plan stays until "Another day?" is answered, so Back can undo it.
    private func notThisTime(_ item: Item) {
        Haptics.tap()
        if item.canPlan {
            withAnimation(.snappy) { askingAgain = true }
        } else {
            answered.insert(item.id)
            clear(item)
            next()
        }
    }

    private func clear(_ item: Item) {
        guard item.modelContext != nil, item.planIsOver else { return }
        item.clearPlan()
        item.updatedAt = .now
        context.saveOrReport()
    }

    private func next() {
        let following = items.indices.dropFirst(index + 1).first { items[$0].planIsOver }
        guard let following else {
            index = items.count
            dismiss()
            return
        }
        withAnimation(.snappy) {
            askingAgain = false
            askingRotation = false
            index = following
        }
    }
}
