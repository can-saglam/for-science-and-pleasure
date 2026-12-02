import SwiftUI

/// The places you keep going back to, across the top of Places: a
/// bookmark shelf, not a tally. Past `shown` it ends in a tile that opens
/// them all as a list.
struct RotationShelf: View {
    let places: [Item]
    let open: (Item) -> Void
    let showAll: () -> Void

    static let shown = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // In line with the cards; the header adds its own 4.
            SectionHeader(title: "In rotation", count: places.count)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(places.prefix(Self.shown)) { item in
                        RotationTile(item: item) { open(item) }
                    }
                    if places.count > Self.shown {
                        AllTile(count: places.count, action: showAll)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// The tile size, shared so the All tile lines up with the places.
private enum TileSize {
    static let photo: CGFloat = 96
    static func width(_ type: DynamicTypeSize) -> CGFloat { type.isAccessibilitySize ? 220 : 136 }
}

private struct RotationTile: View {
    let item: Item
    let open: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var planning = false

    private var width: CGFloat { TileSize.width(typeSize) }

    /// Where it is, else what it is.
    private var detail: String? {
        [item.area, item.category.map(Item.categoryLabel)].compactMap { $0?.isEmpty == false ? $0 : nil }.first
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                photo
                    .frame(width: width, height: TileSize.photo)
                    .clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.display(.small))
                        .foregroundStyle(AppBackground.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(AppBackground.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 12)
                .frame(width: width, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .top)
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
            if item.canPlan || item.upcomingPlan != nil {
                Button {
                    Haptics.tap()
                    planning = true
                } label: {
                    Label(item.upcomingPlan == nil ? "Plan a day" : "Change plan", systemImage: "calendar")
                }
            }
            Button {
                Haptics.tap()
                withAnimation(.snappy) { item.takeOutOfRotation() }
            } label: {
                Label("Take out of rotation", systemImage: "minus.circle")
            }
        }
        .sheet(isPresented: $planning) { PlanSheet(item: item) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityActions {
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

/// The shelf's last tile once it's full: every place in rotation.
private struct AllTile: View {
    let count: Int
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "arrow.right")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .glassEffect(.regular, in: .circle)
                Text("All \(count)")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(AppBackground.ink)
            .frame(width: TileSize.width(typeSize) * 0.7)
            .frame(maxHeight: .infinity)
            .background(AppBackground.fill, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("All \(count) in rotation")
    }
}

/// Every place in rotation, as the list's own cards.
struct RotationListSheet: View {
    let places: [Item]
    let open: (Item) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(places) { item in
                    ItemCardRow(item: item) { open(item) }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 1)
            .contentMargins(.top, 4, for: .scrollContent)
            .appBackground(AppBackground.sheet)
            .sheetTitle("In rotation") { dismiss() }
        }
        .foregroundStyle(AppBackground.ink)
        .appColorScheme()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
