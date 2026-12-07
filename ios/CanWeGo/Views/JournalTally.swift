import SwiftUI

/// One year of the journal, its saves split by month, newest first.
struct JournalYear: Identifiable {
    let year: Int
    let months: [JournalMonth]
    var id: Int { year }
    var count: Int { months.reduce(0) { $0 + $1.items.count } }

    /// `items` must already run newest first by `date`.
    static func group(_ items: [Item], by date: (Item) -> Date) -> [JournalYear] {
        let calendar = DayString.calendar
        var years: [JournalYear] = []
        var months: [JournalMonth] = []
        var current: [Item] = []
        var key: (year: Int, month: Int)?
        func closeMonth() {
            guard let key, !current.isEmpty else { return }
            months.append(JournalMonth(year: key.year, month: key.month, items: current))
            current = []
        }
        func closeYear() {
            closeMonth()
            guard let key, !months.isEmpty else { return }
            years.append(JournalYear(year: key.year, months: months))
            months = []
        }
        for item in items {
            let parts = calendar.dateComponents([.year, .month], from: date(item))
            let next = (year: parts.year ?? 0, month: parts.month ?? 1)
            if let key, key.year != next.year {
                closeYear()
            } else if let key, key.month != next.month {
                closeMonth()
            }
            key = next
            current.append(item)
        }
        closeYear()
        return years
    }
}

struct JournalMonth: Identifiable {
    let year: Int
    let month: Int
    let items: [Item]
    var id: Int { year * 100 + month }
    /// The home calendar carries no month names; the system one does.
    var name: String { Calendar.current.standaloneMonthSymbols[month - 1] }
}

/// "October", quiet, over that month's saves.
struct JournalMonthLabel: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppBackground.secondaryInk)
            .padding(.leading, 4)
            .padding(.top, 6)
    }
}

extension Item {
    /// The day it was marked done, or failing that (saves done before
    /// 0045) the planned day, if that's gone by.
    var wentDay: String? {
        let today = DayString.today()
        if let wentOn { return wentOn }
        if let planOn, planOn <= today { return planOn }
        // A one-day event can only have been gone to on its day.
        if isEvent, let startsOn, endsOn == nil || endsOn == startsOn, startsOn <= today { return startsOn }
        return nil
    }

    /// For counting by year: the known day, else when it was last touched.
    var wentDate: Date {
        wentDay.flatMap(DayString.date) ?? updatedAt
    }

    /// "Went 10 Sep" on a journal card, when the day is known.
    var wentLabel: String? {
        wentDay.flatMap { DayString.text($0, .dateTime.day().month(.abbreviated)) }.map { "Went \($0)" }
    }

    /// "Sat 6" on a journal card under its month.
    var wentDayLabel: String? {
        wentDay.flatMap { DayString.text($0, .dateTime.weekday(.abbreviated).day()) }
    }

    /// "Ended 4 Oct" on a missed card in the archive.
    var endedLabel: String? {
        (endsOn ?? startsOn).flatMap { DayString.text($0, .dateTime.day().month(.abbreviated)) }.map { "Ended \($0)" }
    }
}
