import SwiftUI

/// On a place in rotation's page: that it's ours, how often and how long
/// since, and every visit with who went.
struct RotationSection: View {
    let item: Item

    /// The log stays a glance; the rest is a tap away.
    @State private var showingAll = false
    private let shown = 5

    var body: some View {
        let log = item.visitLog
        VStack(alignment: .leading, spacing: 16) {
            Label("In rotation", systemImage: "arrow.trianglehead.2.clockwise")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppBackground.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(AppBackground.accent.opacity(0.16), in: .capsule)

            HStack(alignment: .top, spacing: 8) {
                stat("\(log.count)", log.count == 1 ? "time" : "times")
                if let since = item.sinceLastVisit {
                    // "Today since last" reads wrong; a day or two is just the last visit.
                    stat(since, since == "Today" || since == "Yesterday" ? "last visit" : "since last")
                }
                // One visit is its own first time.
                if log.count > 1, let first = log.last.flatMap({ DayString.text($0.on, .dateTime.month(.abbreviated).year()) }) {
                    stat(first, "first time")
                }
            }

            if !log.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "Visits", spaced: false)
                        .font(.footnote.weight(.semibold))
                        .padding(.bottom, 4)
                    ForEach(Array((showingAll ? log : Array(log.prefix(shown))).enumerated()), id: \.offset) { _, visit in
                        visitRow(visit)
                    }
                    if log.count > shown, !showingAll {
                        Button("All \(log.count)") {
                            Haptics.tap()
                            withAnimation(.snappy) { showingAll = true }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppBackground.accent)
                        .frame(minHeight: 44)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.displayBold(.stat))
                .foregroundStyle(AppBackground.ink)
            Text(label)
                .font(.footnote)
                .foregroundStyle(AppBackground.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func visitRow(_ visit: Visit) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(DayString.text(visit.on, .dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? visit.on)
                .font(.subheadline)
                .foregroundStyle(AppBackground.ink)
            Spacer(minLength: 8)
            if let who = who(visit) {
                Text(who)
                    .font(.subheadline)
                    .foregroundStyle(AppBackground.secondaryInk)
            }
        }
        .frame(minHeight: 40)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AppBackground.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    /// Only worth saying in a shared list.
    private func who(_ visit: Visit) -> String? {
        guard Voice.plural, let by = visit.by else { return nil }
        if by == SupabaseAuth.shared.userId { return "You" }
        return MembersStore.shared.name(forUser: by)
    }
}
