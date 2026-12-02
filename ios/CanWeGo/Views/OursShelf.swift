import SwiftUI

/// The places in rotation, across the top of Places: the one you've been
/// away from longest first, so the shelf itself says where's due.
struct OursShelf: View {
    let places: [Item]
    let open: (Item) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // In line with the cards; the header adds its own 4.
            SectionHeader(title: "Ours", count: places.count)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(places) { item in
                        OursTile(item: item) { open(item) }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

private struct OursTile: View {
    let item: Item
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var planning = false

    private var width: CGFloat { typeSize.isAccessibilitySize ? 220 : 136 }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                photo
                    .frame(width: width, height: 96)
                    .clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.display(.small))
                        .foregroundStyle(AppBackground.ink)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    if let since = item.sinceLastVisit {
                        Text(since)
                            .font(.footnote)
                            .foregroundStyle(AppBackground.secondaryInk)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 12)
                .frame(width: width, alignment: .leading)
            }
            .background(ItemCard.background(item.accentColor))
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(ItemCard.border(item.accentColor), lineWidth: 1)
            )
            .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.card, style: .continuous))
        .contextMenu {
            Button {
                Haptics.success()
                item.wentAgain()
            } label: {
                Label("We went again", systemImage: "checkmark")
            }
            if item.canPlan {
                Button {
                    Haptics.tap()
                    planning = true
                } label: {
                    Label(item.upcomingPlan == nil ? "Plan a day" : "Change plan", systemImage: "calendar")
                }
            }
            Divider()
            Button {
                Haptics.tap()
                withAnimation(.snappy) { item.takeOutOfRotation() }
            } label: {
                Label("Take out of rotation", systemImage: "minus.circle")
            }
        }
        .sheet(isPresented: $planning) { PlanSheet(item: item) }
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            Button("We went again") { item.wentAgain() }
            Button("Take out of rotation") { item.takeOutOfRotation() }
        }
    }

    @ViewBuilder
    private var photo: some View {
        if let url = item.imageUrl.flatMap(URL.init(string:)) {
            CachedImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    item.accentColor.opacity(0.5)
                }
            }
        } else {
            item.accentColor.opacity(0.5)
        }
    }
}

extension Item {
    /// How long since the last visit, for the shelf: "5 weeks".
    var sinceLastVisit: String? {
        guard let wentOn, let offset = DayString.daysFromToday(wentOn) else { return nil }
        let days = max(0, -offset)
        switch days {
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2..<14: return "\(days) days"
        case 14..<61: return "\(days / 7) weeks"
        case 61..<365: return "\(days / 30) months"
        default:
            let years = days / 365
            return years == 1 ? "A year" : "\(years) years"
        }
    }
}
