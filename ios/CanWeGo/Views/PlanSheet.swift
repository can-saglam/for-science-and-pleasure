import EventKit
import SwiftData
import SwiftUI
import UserNotifications

/// A save is planned or reminded, not both: the day row, with a bell beside
/// it for a reminder instead. Choosing one drops the other. Once there's a
/// plan the bell goes, since they're going. Only the control that applies
/// shows when the other can't be used.
struct PlanOrRemind: View {
    @Bindable var item: Item

    private var plans: Bool { item.canPlan || item.upcomingPlan != nil }
    private var reminds: Bool { item.canRemind && (!item.availableReminderChoices.isEmpty || item.hasCustomReminder) }
    private var reminded: Bool { item.hasReminder && item.upcomingPlan == nil }

    var body: some View {
        if plans {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    PlanRow(item: item, title: "Pick a day to go")
                    if reminds, item.upcomingPlan == nil {
                        RemindRow(item: item, persist: true, title: "Remind me", compact: true)
                            .transition(.opacity)
                    }
                }
                if reminds, reminded {
                    NotificationsOffNote()
                        .padding(.leading, 4)
                }
            }
            .animation(.snappy, value: item.upcomingPlan)
        } else {
            RemindRow(item: item, persist: true)
        }
    }
}

/// The details' Going row: `title` until there's a plan, then the day
/// (and time). Opens the picker.
struct PlanRow: View {
    @Bindable var item: Item
    var title = "Plan a day"
    @State private var picking = false

    var body: some View {
        if item.canPlan || item.upcomingPlan != nil {
            Button {
                Haptics.tap()
                picking = true
            } label: {
                chip
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.upcomingPlan == nil ? title : "Going")
            .accessibilityValue(item.planRowText ?? "")
            .accessibilityHint("Pick the day you\u{2019}re going")
            .sheet(isPresented: $picking) {
                PlanSheet(item: item)
            }
        }
    }

    private var chip: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .font(.subheadline)
                .foregroundStyle(AppBackground.ink.opacity(0.35))
                .frame(width: 22)
            Text(item.upcomingPlan == nil ? title : "Going")
            Spacer()
            HStack(spacing: 5) {
                if let text = item.planRowText {
                    Text(text)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(AppBackground.theme.isLight ? AppBackground.secondaryInk : AppBackground.ink.opacity(0.55))
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.field, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A save's showings where its dates would go, in the capture preview and
/// the details: a few as chips, more as a count. With `choose`, a chip
/// opens the plan on that showing; without, they only say when it's on.
struct ShowingsLine: View {
    let showings: [Showing]
    let dateLine: String?
    var choose: ((Showing) -> Void)? = nil

    /// Past this many, a list of showings is too long to scan: the details
    /// give a count and the plan sheet opens on its calendar.
    static let chipLimit = 6

    var body: some View {
        if showings.count > Self.chipLimit {
            Text([dateLine, "\(showings.count) showings"].compactMap(\.self).joined(separator: " · "))
                .foregroundStyle(AppBackground.secondaryInk)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(showings, id: \.self) { chip($0) }
                }
            }
            .scrollClipDisabled()
            // Chips run on past the trailing edge, but stop at the leading
            // one rather than slide over the row's glyph.
            .mask { Rectangle().padding(.trailing, -1_000).padding(.vertical, -8) }
        }
    }

    @ViewBuilder
    private func chip(_ showing: Showing) -> some View {
        let label = HStack(spacing: 5) {
            Text(DayString.text(showing.date, .dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? showing.date)
                .foregroundStyle(AppBackground.secondaryInk)
            if let time = showing.time {
                Text(OpeningHours.time(time))
                    .monospacedDigit()
                    .foregroundStyle(AppBackground.ink)
            }
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background(AppBackground.fill, in: .capsule)
        .contentShape(.capsule)

        let spoken = [
            DayString.text(showing.date, .dateTime.weekday(.wide).day().month(.wide)) ?? showing.date,
            showing.time.map(OpeningHours.time),
            showing.note,
        ].compactMap(\.self).joined(separator: ", ")

        if let choose {
            Button {
                Haptics.tap()
                choose(showing)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
            .accessibilityHint("Plan this showing")
        } else {
            label
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }
}

/// Picks the day, and maybe the time, the group means to go: a calendar a
/// month to a page, from this week (days outside the event's run can't be
/// picked; days the venue is usually closed are marked but can), and an
/// optional time. A save with a few showings opens on those instead, the
/// calendar one tap away; in it, showing days are marked and picking one
/// offers its times. Says when it'll be on the Lock Screen, and warns
/// when the time falls outside the venue's hours. Everything is on the
/// home clock, like reminders.
struct PlanSheet: View {
    @Bindable var item: Item
    /// Called after a save or a removal, before the sheet goes.
    var onFinish: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    /// Asked once, on the first plan made before notifications were
    /// ever asked for: the moment a nudge plainly helps.
    @AppStorage("cwg.plan.nudgeAsked") private var nudgeAsked = false
    @State private var askNudge = false
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var day: String?
    @State private var timed: Bool
    @State private var time: Date
    /// The calendar page showing, and which way it last turned.
    @State private var page: Int
    @State private var forward = true
    @State private var hours: OpeningHours?
    /// The time put forward for them; nil once they've picked their own.
    @State private var suggested: String?
    /// Half height for the showings list; the calendar needs the rest.
    @State private var detent: PresentationDetent
    /// The showings list in place of the calendar.
    @State private var listing: Bool
    /// They want a time of their own on a showing day, not one of its times.
    @State private var ownTime: Bool
    /// Kept on this phone: someone who wants plans in Calendar wants them
    /// all there.
    @AppStorage("plansToCalendar") private var addsToCalendar = false
    @State private var calendarRefused = false
    /// The day line's height, when it's all the sheet holds.
    @State private var strandedLine: CGFloat = 30

    private let showings: [Showing]
    private let pages: [DayPage]

    /// The first calendar page runs at least this many days.
    private static let soonDays = 14
    private static let defaultTime = "14:00"

    /// `showing`: the one they tapped in the details, picked from the start.
    /// Otherwise nothing is picked until they pick it, unless there's
    /// already a plan: no day should look chosen that they didn't choose.
    init(item: Item, showing chosen: Showing? = nil, onFinish: (() -> Void)? = nil) {
        self.item = item
        self.onFinish = onFinish
        let today = DayString.today()
        let planned = item.upcomingPlan
        let list = Self.showings(of: item)
        showings = list
        let showing = chosen
        let plannedShowings = list.filter { $0.date == planned }
        let plannedIsShowing = plannedShowings.contains { $0.time == item.planTime }
        let listing = !list.isEmpty && list.count <= ShowingsLine.chipLimit
            && (chosen != nil || planned == nil || plannedIsShowing)
        _listing = State(initialValue: listing)
        _ownTime = State(initialValue: chosen == nil && !plannedShowings.isEmpty && !plannedIsShowing)
        let first = max(today, showing?.date ?? item.plannableDays?.lowerBound ?? today)
        let day = showing?.date ?? planned
        _day = State(initialValue: day)
        let pages = Self.pages(from: today, through: item.plannableDays?.upperBound ?? today)
        self.pages = pages
        _page = State(initialValue: Self.index(of: day ?? first, in: pages))
        let own = showing != nil ? showing?.time : planned != nil ? item.planTime : nil
        _timed = State(initialValue: own != nil)
        let clock = own ?? Self.suggestedTime(day: day, ranges: nil)
        _time = State(initialValue: DayString.instant(day: today, time: clock) ?? .now)
        _suggested = State(initialValue: own == nil ? clock : nil)
        _detent = State(initialValue: listing ? .medium : .large)
    }

    /// Whole weeks from `start` to `end`, and what to call them.
    struct DayPage: Equatable {
        let start: String
        let end: String
        let title: String

        var days: [String] {
            let count = (DayString.daysBetween(start, end) ?? 0) + 1
            return (0..<count).compactMap { DayString.addingDays($0, to: start) }
        }
    }

    /// The calendar's pages through `last`. The first starts this week, so
    /// it never opens on a month of days gone, and runs to the month's end
    /// but at least two weeks; each after is the next month, in whole
    /// weeks, none shown twice.
    static func pages(from today: String, through last: String) -> [DayPage] {
        let firstWeekday = Locale.current.calendar.firstWeekday
        func weekStart(_ d: String) -> String {
            guard let n = DayString.dayNumber(d) else { return d }
            let weekday = ((n + 4) % 7 + 7) % 7 + 1 // 1970-01-01 was a Thursday
            return DayString.addingDays(-((weekday - firstWeekday + 7) % 7), to: d) ?? d
        }
        func monthEnd(_ d: String) -> String {
            let y = Int(d.prefix(4)) ?? 1970, m = Int(d.dropFirst(5).prefix(2)) ?? 1
            let next = m == 12 ? String(format: "%04d-01-01", y + 1) : String(format: "%04d-%02d-01", y, m + 1)
            return DayString.addingDays(-1, to: next) ?? d
        }
        func month(_ d: String, year: Bool = true) -> String {
            DayString.text(d, year ? .dateTime.month(.wide).year() : .dateTime.month(.wide)) ?? d
        }

        let soon = DayString.addingDays(soonDays - 1, to: today) ?? today
        var lastDay = max(monthEnd(today), soon)
        var title = soon.prefix(7) == today.prefix(7) ? month(today)
            : "\(month(today, year: soon.prefix(4) != today.prefix(4))) – \(month(soon))"
        var start = weekStart(today)
        var pages: [DayPage] = []
        repeat {
            let end = DayString.addingDays(6, to: weekStart(lastDay)) ?? lastDay
            pages.append(DayPage(start: start, end: end, title: title))
            start = DayString.addingDays(1, to: end) ?? end
            let anchor = DayString.addingDays(6, to: start) ?? start
            lastDay = monthEnd(anchor)
            title = month(anchor)
        } while start <= last && pages.count < 60
        return pages
    }

    static func index(of day: String, in pages: [DayPage]) -> Int {
        pages.firstIndex { day <= $0.end } ?? max(0, pages.count - 1)
    }

    /// The listed showings that can still be planned: in the run, and not
    /// already started today.
    static func showings(of item: Item) -> [Showing] {
        guard let range = item.plannableDays else { return [] }
        let today = DayString.today()
        return item.showings.filter { showing in
            guard range.contains(showing.date) else { return false }
            guard showing.date == today, let time = showing.time,
                  let at = DayString.instant(day: today, time: time)
            else { return true }
            return at > .now
        }
    }

    /// 14:00 when the venue is open then with an hour to spare, otherwise the
    /// first whole hour it's open that day; today, never sooner than a whole
    /// hour at least an hour out.
    private static func suggestedTime(day: String?, ranges: [OpeningHours.Range]?) -> String {
        func hm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        let usual = OpeningHours.minutes(defaultTime)
        var earliest = 0
        if day == nil || day == DayString.today() {
            let now = DayString.calendar.dateComponents([.hour, .minute], from: .now)
            let soon = (now.hour ?? 0) * 60 + (now.minute ?? 0) + 60
            earliest = min(23 * 60, (soon + 59) / 60 * 60)
        }
        if let ranges, !ranges.isEmpty, !OpeningHours.isAllDay(ranges) {
            let fits = ranges.contains {
                usual >= max(OpeningHours.minutes($0.open), earliest) && usual <= OpeningHours.closeMinutes($0) - 60
            }
            if fits { return defaultTime }
            for range in ranges {
                let start = max((OpeningHours.minutes(range.open) + 59) / 60 * 60, earliest)
                if start < OpeningHours.closeMinutes(range), start < 24 * 60 { return hm(start) }
            }
        }
        return hm(max(usual, earliest))
    }

    /// Follows the day (and its hours) until they set a time of their own.
    private func resuggest() {
        guard let suggested else { return }
        guard clock == suggested else {
            self.suggested = nil
            return
        }
        let next = Self.suggestedTime(day: day, ranges: day.flatMap(ranges))
        guard next != suggested, let at = DayString.instant(day: today, time: next) else { return }
        time = at
        self.suggested = next
    }

    private var today: String { DayString.today() }

    /// From the page with the first day that can be picked to the last.
    private var pageRange: ClosedRange<Int> {
        let first = Self.index(of: max(today, range?.lowerBound ?? today), in: pages)
        return min(first, page)...(pages.count - 1)
    }

    private var range: ClosedRange<String>? { item.plannableDays }

    private func pickable(_ day: String) -> Bool { range?.contains(day) ?? false }

    /// Planned, but no day is left to move it to (its dates were edited
    /// to end before it): the plan's day and the way to remove it, with
    /// no calendar of crossed-out days.
    private var stranded: Bool { range == nil && item.upcomingPlan != nil }

    /// Cut to the day line: the title bar above it, the button below.
    private var strandedDetent: PresentationDetent {
        typeSize.isAccessibilitySize ? .large : .height(strandedLine + 190)
    }

    private var showingDays: Set<String> { Set(showings.map(\.date)) }

    private var clock: String { DayString.time(time) }

    private var venueName: String {
        if item.isPlace { return item.title }
        return item.venue ?? "The venue"
    }

    private func ranges(_ day: String) -> [OpeningHours.Range]? {
        hours?.ranges(on: day)
    }

    private var timeHasPassed: Bool {
        guard timed, let day, day == today,
              let at = DayString.instant(day: day, time: clock)
        else { return false }
        return at <= .now
    }

    private var canSave: Bool {
        guard let day, pickable(day) else { return false }
        return !timeHasPassed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if stranded {
                        dayLine(day)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { strandedLine = $0 }
                    } else if listing {
                        showingsList
                    } else {
                        // The answer first, then the ways to change it.
                        // Nothing until there's an answer: the title
                        // already asks.
                        if day != nil {
                            dayLine(day)
                                .transition(.opacity)
                        }

                        calendar
                            .padding(8)
                            .background(AppBackground.wash(0.035), in: .rect(cornerRadius: Radius.card, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                                    .strokeBorder(AppBackground.ink.opacity(0.08), lineWidth: 1)
                            )

                        if canList {
                            showingsLink
                        }

                        timeSection
                    }

                    if !stranded {
                        calendarToggle

                        notes
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
            // Pinned, so saving is in reach at half height and at big text
            // sizes alike. Floating like the detail drawer's actions.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FloatingActions {
                    if stranded {
                        removeOnly
                    } else if item.upcomingPlan != nil {
                        FloatingCircleButton("Remove plan", systemImage: "calendar.badge.minus", tint: AppBackground.destructive) {
                            finish(nil)
                        }
                    }
                    if !stranded {
                        FloatingMainButton("Save plan", systemImage: "checkmark") {
                            guard let day else { return }
                            Haptics.success()
                            finish((day, timed ? clock : nil))
                        }
                        .disabled(!canSave)
                        // Dimmed says it; VoiceOver gets the reason.
                        .accessibilityHint(day == nil ? "Pick a day first" : "")
                    }
                }
            }
            .background { ThemeFill(color: AppBackground.sheet) }
            .sheetTitle(stranded ? "Your plan" : "Plan a day") { dismiss() }
        }
        .presentationDetents(stranded ? [strandedDetent] : [.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(AppBackground.sheet)
        .alert("Want a nudge on the day?", isPresented: $askNudge) {
            Button("Yes") {
                #if !APP_EXTENSION
                Task {
                    await PushRegistrar.requestNow()
                    dismiss()
                }
                #endif
            }
            Button("Not now", role: .cancel) { dismiss() }
        } message: {
            Text("Notifications tell you on the day, and when someone on your list plans something.")
        }
        .onAppear {
            if typeSize.isAccessibilitySize { detent = .large } else if stranded { detent = strandedDetent }
        }
        .onChange(of: strandedLine) { _, _ in if stranded { detent = strandedDetent } }
        .onChange(of: day) { _, day in
            resuggest()
            settle(on: day)
        }
        .onChange(of: hours) { _, _ in resuggest() }
        .onChange(of: timed) { _, on in
            if on { resuggest() }
        }
        .task { await loadHours() }
    }

    /// The bar when the plan can only go: one button that says so.
    private var removeOnly: some View {
        Button {
            Haptics.tap()
            finish(nil)
        } label: {
            Label("Remove plan", systemImage: "calendar.badge.minus")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20)
                .frame(minHeight: 54)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppBackground.destructive)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    // MARK: - Showings

    /// Few enough to list instead of the calendar.
    private var canList: Bool { !showings.isEmpty && showings.count <= ShowingsLine.chipLimit }

    private func showings(on day: String) -> [Showing] { showings.filter { $0.date == day } }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppBackground.secondaryInk)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// One tap picks a showing's day and time; another day is a tap away.
    private var showingsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("Showings")
            VStack(spacing: 6) {
                ForEach(showings, id: \.self) { showingRow($0) }
            }
            Button {
                Haptics.tap()
                withAnimation(.snappy) {
                    listing = false
                    if let day { page = Self.index(of: day, in: pages) }
                }
                detent = .large
            } label: {
                Label("Another day", systemImage: "calendar")
                    .font(.subheadline)
            }
            .tint(AppBackground.ink)
            .padding(.top, 6)
        }
    }

    /// "Sat 10 Oct   10:30   Paintworks, Bristol".
    private func showingRow(_ showing: Showing) -> some View {
        let chosen = isChosen(showing)
        return Button {
            Haptics.selection()
            choose(showing)
        } label: {
            HStack(spacing: 12) {
                Text(DayString.text(showing.date, .dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? showing.date)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(chosen ? AppBackground.base.opacity(0.8) : AppBackground.secondaryInk)
                    .frame(minWidth: 88, alignment: .leading)
                Text(showing.time.map(OpeningHours.time) ?? "Any time")
                    .font(.body.weight(chosen ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(chosen ? AppBackground.base : AppBackground.ink)
                Spacer(minLength: 8)
                if let note = showing.note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(chosen ? AppBackground.base.opacity(0.8) : AppBackground.secondaryInk)
                        .lineLimit(1)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(chosen ? AppBackground.ink : AppBackground.fill)
            }
            .contentShape(.rect(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(showing))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func spoken(_ showing: Showing) -> String {
        [
            DayString.text(showing.date, .dateTime.weekday(.wide).day().month(.wide)) ?? showing.date,
            showing.time.map(OpeningHours.time),
            showing.note,
        ].compactMap(\.self).joined(separator: ", ")
    }

    /// A day picked in the calendar that has showings starts on its first one,
    /// so what's highlighted is what gets saved.
    private func settle(on day: String?) {
        ownTime = false
        guard let day, !showings.contains(where: isChosen),
              let first = showings(on: day).first
        else { return }
        choose(first)
    }

    private func isChosen(_ showing: Showing) -> Bool {
        guard day == showing.date else { return false }
        guard let time = showing.time else { return !timed }
        return timed && clock == time
    }

    private func choose(_ showing: Showing) {
        withAnimation(.snappy) {
            day = showing.date
            if let clock = showing.time, let at = DayString.instant(day: today, time: clock) {
                time = at
                timed = true
                suggested = nil
            } else {
                timed = false
            }
            show(showing.date)
        }
    }

    /// The day's own times where the time row would go, and a way out to
    /// one of their own.
    @ViewBuilder
    private var timeSection: some View {
        if let day, !ownTime, case let times = showings(on: day), !times.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                header(times.count == 1 ? "Showing" : "Showings that day")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(times, id: \.self) { timeChip($0) }
                        otherTimeChip
                    }
                    // Every chip as tall as the tallest, noted or not.
                    .fixedSize(horizontal: false, vertical: true)
                }
                .scrollClipDisabled()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Add a time", isOn: $timed.animation(.snappy))
                if timed {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, DayString.timeZone)
                }
            }
            .tint(AppBackground.toggleTint)
            .padding(12)
            .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
        }
    }

    private var otherTimeChip: some View {
        Button {
            Haptics.tap()
            withAnimation(.snappy) {
                ownTime = true
                timed = true
            }
        } label: {
            Text("Other time")
                .font(.subheadline)
                .foregroundStyle(AppBackground.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(AppBackground.quaternaryInk, lineWidth: 1)
                }
                .contentShape(.rect(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// "18:15" and the note the page printed with it.
    private func timeChip(_ showing: Showing) -> some View {
        let chosen = isChosen(showing)
        return Button {
            Haptics.selection()
            choose(showing)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(showing.time.map(OpeningHours.time) ?? "Any time")
                    .font(.body.weight(chosen ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(chosen ? AppBackground.base : AppBackground.ink)
                if let note = showing.note {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(chosen ? AppBackground.base.opacity(0.8) : AppBackground.secondaryInk)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minWidth: 72, minHeight: 44, maxHeight: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(chosen ? AppBackground.ink : AppBackground.fill)
            }
            .contentShape(.rect(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(showing))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// Back to the showings list from the calendar.
    private var showingsLink: some View {
        Button {
            Haptics.tap()
            withAnimation(.snappy) {
                listing = true
                if !showings.contains(where: isChosen),
                   let back = showings.first(where: { $0.date == day }) ?? showings.first {
                    choose(back)
                }
            }
        } label: {
            Label("Showings", systemImage: "list.bullet")
        }
        .font(.subheadline)
        .tint(AppBackground.ink)
    }

    // MARK: - Days

    /// "October 2026  ‹ ›" over the weekdays and the page's days. Swipes
    /// turn the page too.
    private var calendar: some View {
        let current = pages[page]
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                Text(current.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppBackground.ink)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                turnButton(-1)
                turnButton(1)
            }
            .padding(.leading, 6)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(current.days.prefix(7), id: \.self) { d in
                    Text(DayString.text(d, .dateTime.weekday(.abbreviated)) ?? "")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(AppBackground.secondaryInk)
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }
            .accessibilityHidden(true)

            ZStack(alignment: .top) {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(current.days, id: \.self) { dayCell($0) }
                }
                .id(page)
                .transition(.push(from: forward ? .trailing : .leading))
            }
            .clipped()
        }
        .contentShape(.rect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                // Toward the leading edge is forward, whichever way the
                // language reads.
                let dx = drag.translation.width * (layoutDirection == .rightToLeft ? -1 : 1)
                guard abs(dx) > 50, abs(dx) > abs(drag.translation.height) * 1.5 else { return }
                turn(dx < 0 ? 1 : -1)
            }
        )
    }

    private func turnButton(_ by: Int) -> some View {
        let enabled = pageRange.contains(page + by)
        return Button {
            turn(by)
        } label: {
            Image(systemName: by < 0 ? "chevron.backward" : "chevron.forward")
                .font(.body.weight(.semibold))
                .foregroundStyle(AppBackground.ink.opacity(enabled ? 1 : 0.25))
                .frame(width: 44, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(by < 0 ? "Previous month" : "Next month")
    }

    private func turn(_ by: Int) {
        guard pageRange.contains(page + by) else { return }
        Haptics.selection()
        forward = by > 0
        withAnimation(.snappy) { page += by }
    }

    /// Turns to the page with `d` on it.
    private func show(_ d: String) {
        let target = Self.index(of: d, in: pages)
        guard target != page else { return }
        forward = target > page
        page = target
    }

    private func dayCell(_ d: String) -> some View {
        let past = d < today
        let open = pickable(d)
        let selected = d == day
        let shows = open && showingDays.contains(d)
        // A showing that day says it's on, whatever the usual hours.
        let closed = !shows && ranges(d)?.isEmpty == true
        let dot: Color = shows
            ? (selected ? AppBackground.base : AppBackground.ink)
            : closed && open ? AppBackground.warning : .clear
        return Button {
            Haptics.selection()
            withAnimation(.snappy) { day = d }
        } label: {
            VStack(spacing: 2) {
                // Where a new month starts, its name; elsewhere the same
                // space, so every row lines up.
                Text(d.hasSuffix("-01") ? DayString.text(d, .dateTime.month(.abbreviated)) ?? "" : " ")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(selected ? AppBackground.base.opacity(0.8) : AppBackground.secondaryInk)
                Text(DayString.text(d, .dateTime.day()) ?? "")
                    .font(.body.weight(selected ? .semibold : .regular))
                    .monospacedDigit()
                    .strikethrough(!open && !past)
                    .foregroundStyle(
                        selected ? AppBackground.base
                            : open ? AppBackground.ink
                            : AppBackground.secondaryInk.opacity(past ? 0.35 : 0.5)
                    )
                Circle()
                    .fill(dot)
                    .frame(width: 4, height: 4)
            }
            // Seven to a row: past this size the date breaks over two lines
            // and the month clips.
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .fill(selected ? AppBackground.ink : past ? .clear : AppBackground.wash(open ? 0.06 : 0.02))
            }
            .overlay {
                if d == today && !selected {
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(AppBackground.ink.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(.rect(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .accessibilityLabel(
            (d == today ? "Today, " : "") + (DayString.text(d, .dateTime.weekday(.wide).day().month(.wide)) ?? d)
        )
        .accessibilityValue(shows ? "Showing" : closed && open ? "Usually closed" : open || past ? "" : "Not on")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHidden(past)
    }

    /// "Tuesday 6 October at 15:00" over "Open 10:00–18:00", once a day is
    /// picked.
    private func dayLine(_ d: String?) -> some View {
        let name = d.map { d in
            let date = DayString.text(d, .dateTime.weekday(.wide).day().month(.wide)) ?? d
            return timed ? "\(date) at \(OpeningHours.time(clock))" : date
        }
        var open = ""
        if let d, let hours, let r = hours.ranges(on: d) {
            let exact = hours.knowsExactly(d)
            open = r.isEmpty ? (exact ? "Closed" : "Usually closed") : "Open \(OpeningHours.rangesText(r))"
        }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name ?? "Pick a day")
                .font(.title3.weight(.bold))
                .foregroundStyle(name == nil ? AppBackground.secondaryInk : AppBackground.ink)
            if !open.isEmpty {
                Text(open)
                    .font(.subheadline)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
        }
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Calendar

    private var calendarToggle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Add to Calendar", isOn: Binding(
                get: { addsToCalendar },
                set: { on in
                    withAnimation(.snappy) {
                        addsToCalendar = on
                        calendarRefused = false
                    }
                    if on { Task { await askForCalendar() } }
                }
            ))
            if calendarRefused {
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link("Allow calendar access in Settings to add plans.", destination: settings)
                        .font(.footnote)
                        .foregroundStyle(AppBackground.warning)
                }
            } else if addsToCalendar, let day, item.isInCalendar(day: day, time: timed ? clock : nil) {
                Text("Already in your calendar.")
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
        }
        .tint(AppBackground.toggleTint)
        .padding(12)
        .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
    }

    /// Asked when switched on, so a no turns it back off here rather than
    /// failing quietly after Save.
    private func askForCalendar() async {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .writeOnly, .fullAccess: return
        case .notDetermined:
            if (try? await EKEventStore().requestWriteOnlyAccessToEvents()) == true { return }
        default: break
        }
        withAnimation(.snappy) {
            addsToCalendar = false
            calendarRefused = true
        }
    }

    // MARK: - What it means

    @ViewBuilder
    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let warning {
                Label(warning, systemImage: "exclamationmark.circle")
                    .foregroundStyle(AppBackground.warning)
            }
            if let lockScreen {
                Text(lockScreen)
            }
            if awayFromHome {
                Text("Times are in \(homeZoneName) time, your list\u{2019}s home city.")
            }
        }
        .font(.footnote)
        .foregroundStyle(AppBackground.secondaryInk)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var warning: String? {
        guard let day else { return nil }
        if timeHasPassed { return "That time has already gone today." }
        guard let r = ranges(day) else { return nil }
        let exact = hours?.knowsExactly(day) ?? false
        if r.isEmpty {
            return exact
                ? "\(venueName) is closed that day."
                : "\(venueName) is usually closed that day."
        }
        guard timed, OpeningHours.range(r, containing: clock) == nil else { return nil }
        if OpeningHours.isAllDay(r) { return nil }
        return "\(venueName) is open \(OpeningHours.rangesText(r)) that day."
    }

    /// "It will appear on your Lock Screen from 16:00 to 18:00." The server's rule: an
    /// hour before the time (10:00 without one), until closing, four hours
    /// after the time, or midnight, whichever comes first.
    private var lockScreen: String? {
        guard let day, !timeHasPassed else { return nil }
        let t = timed ? OpeningHours.minutes(clock) : nil
        var start = t.map { max(0, $0 - 60) } ?? 10 * 60
        if day == today {
            let now = DayString.calendar.dateComponents([.hour, .minute], from: .now)
            let nowMinutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
            if t == nil && nowMinutes >= 23 * 60 { return nil }
            start = max(start, nowMinutes)
        }
        var end = min(start + 8 * 60, 24 * 60)
        if let t { end = min(end, t + 4 * 60) }
        if let r = ranges(day), !r.isEmpty {
            let within = t.flatMap { OpeningHours.range(r, containing: String(format: "%02d:%02d", $0 / 60, $0 % 60)) }
                ?? (t == nil ? r.last : nil)
            if let within {
                let close = OpeningHours.closeMinutes(within)
                if close < 24 * 60 && close > start { end = min(end, close) }
            }
        }
        guard end - start > 15 else { return nil }
        func hm(_ m: Int) -> String {
            m >= 24 * 60 ? "midnight" : OpeningHours.time(String(format: "%02d:%02d", m / 60, m % 60))
        }
        return "It will appear on your Lock Screen from \(hm(start)) to \(hm(end))."
    }

    private var homeZoneName: String {
        let zone = DayString.timeZone
        return zone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") }
            ?? zone.identifier
    }

    private var awayFromHome: Bool {
        DayString.timeZone.secondsFromGMT(for: time) != TimeZone.current.secondsFromGMT(for: time)
    }

    // MARK: - Saving

    private func finish(_ plan: (day: String, time: String?)?) {
        let moved = plan.map { $0.day != item.planOn || $0.time != item.planTime } ?? false
        if let plan {
            item.setPlan(day: plan.day, time: plan.time)
            item.clearReminder()
            if addsToCalendar, !item.isInCalendar {
                Task { [item] in try? await item.addToCalendar() }
            }
            #if !APP_EXTENSION
            PushRegistrar.register()
            #endif
        } else {
            UndoBin.shared.stashUnplanned(item)
            item.clearPlan()
        }
        item.updatedAt = .now
        context.saveOrReport()
        if moved { Task { [item] in await SupabaseSync.announcePlan(item) } }
        onFinish?()
        #if !APP_EXTENSION
        if plan != nil, !nudgeAsked {
            Task {
                let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                if status == .notDetermined {
                    nudgeAsked = true
                    askNudge = true
                } else {
                    dismiss()
                }
            }
            return
        }
        #endif
        dismiss()
    }

    private func loadHours() async {
        guard item.hoursApply else { return }
        let loaded = await HoursClient.load(item, planning: true)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { hours = loaded }
    }
}
