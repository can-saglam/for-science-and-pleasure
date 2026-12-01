import PhotosUI
import SwiftUI
import UIKit

/// Field-by-field editor for an item — used for parsed drafts in Capture
/// and for editing saved items from the detail sheet. Fields carry quiet
/// leading icons and gather under small section headers, so eight rows
/// read as four little thoughts instead of a wall.
struct ItemForm: View {
    @Bindable var item: Item
    /// What the event had before it became a place, so flipping back
    /// within the same edit brings it all back.
    @State private var eventOnly: EventFields?
    /// The text field being typed in; Return moves on to the next one.
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, venue, area, price, notes }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // First, because it decides which fields follow: a place has
            // no dates, and its title already is the venue.
            Picker("Kind", selection: $item.kind) {
                Text("Event").tag(Item.Kind.event)
                Text("Place").tag(Item.Kind.place)
            }
            .pickerStyle(.segmented)

            section("The basics") {
                field("Name", icon: "pencil.line", text: $item.title, id: .title)
                categoryField
            }

            section("Picture") {
                ThumbnailField(item: item)
            }

            section("Where") {
                if item.isEvent {
                    field("Venue", icon: "building.2", text: optional($item.venue), id: .venue)
                }
                field("Area", icon: "mappin.and.ellipse", text: optional($item.area), id: .area)
            }

            // A hand-picked reminder needs no dates, so a place can keep one.
            if item.isEvent || item.hasCustomReminder {
                section("When") {
                    if item.isEvent {
                        OptionalDateRow(label: "Opens", icon: "calendar", value: $item.startsOn, latest: item.endsOn)
                        OptionalDateRow(label: "Closes", icon: "calendar.badge.checkmark", value: $item.endsOn, earliest: item.startsOn)
                    }
                    RemindRow(item: item)
                }
            }

            section("Extras") {
                field("Price", icon: "banknote", text: optional($item.price), id: .price)

                // Notes run to several lines, so Return there is a new line.
                LabeledField("Notes", icon: "note.text", top: true) {
                    TextField(
                        "",
                        text: optional($item.notes),
                        prompt: nil,
                        axis: .vertical
                    )
                    .foregroundStyle(AppBackground.ink)
                    .lineLimit(2...5)
                    .focused($focus, equals: .notes)
                    .accessibilityLabel("Notes")
                }
                .padding(12)
                .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
            }
        }
        // Hidden dates would still count: a place with a closing date
        // drops into Missed the day after. So a place saves without them.
        .onChange(of: [item.id.uuidString, item.kind]) { old, new in
            // A different item handed in isn't a flip.
            guard old[0] == new[0] else {
                eventOnly = nil
                return
            }
            if new[1] == Item.Kind.place {
                eventOnly = EventFields(item)
                item.startsOn = nil
                item.endsOn = nil
                item.venue = nil
                item.reconcileReminder()
            } else if let stashed = eventOnly {
                stashed.restore(into: item)
                eventOnly = nil
            }
        }
    }

    private struct EventFields {
        let startsOn: String?
        let endsOn: String?
        let venue: String?
        let reminderOffsetDays: Int?
        let reminderAnchor: String?
        let remindAt: String?
        let remindTime: String?

        init(_ item: Item) {
            startsOn = item.startsOn
            endsOn = item.endsOn
            venue = item.venue
            reminderOffsetDays = item.reminderOffsetDays
            reminderAnchor = item.reminderAnchor
            remindAt = item.remindAt
            remindTime = item.remindTime
        }

        /// Only into fields still empty: anything typed as a place stays.
        func restore(into item: Item) {
            item.startsOn = item.startsOn ?? startsOn
            item.endsOn = item.endsOn ?? endsOn
            item.venue = item.venue ?? venue
            guard !item.hasReminder else { return }
            item.reminderOffsetDays = reminderOffsetDays
            item.reminderAnchor = reminderAnchor
            item.remindAt = remindAt
            item.remindTime = remindTime
        }
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Same voice as the library's section headers ("Last chance",
            // "Nearby"): footnote, semibold, a fixed share of the ink —
            // the only all-caps in the app was here.
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppBackground.secondaryInk)
            content()
        }
    }

    /// A text field with its name kept beside it once it's filled, as in
    /// Contacts. Return moves to the next field shown.
    /// No placeholder: the name beside it already says what goes there.
    private func field(_ label: String, icon: String, text: Binding<String>, id: Field) -> some View {
        let next = nextField(after: id)
        return LabeledField(label, icon: icon) {
            TextField("", text: text)
                .foregroundStyle(AppBackground.ink)
                .focused($focus, equals: id)
                .accessibilityLabel(label)
                .submitLabel(next == nil ? .done : .next)
                .onSubmit { focus = next }
        }
    }

    /// The fields in order, skipping the venue a place doesn't have.
    private func nextField(after field: Field) -> Field? {
        let order: [Field] = item.isEvent
            ? [.title, .venue, .area, .price, .notes]
            : [.title, .area, .price, .notes]
        guard let at = order.firstIndex(of: field), at + 1 < order.count else { return nil }
        return order[at + 1]
    }

    /// Picked from this kind's list, so a typo can't start a category of
    /// its own. One that's off the list (typed before, or kept from the
    /// other kind) stays offered until it's changed.
    private var categoryField: some View {
        let current = item.category.map { Item.categoryKey($0.trimmingCharacters(in: .whitespaces)) }
        var keys = item.isPlace ? Item.placeCategories : Item.eventCategories
        if let current, !current.isEmpty, !keys.contains(current) { keys.insert(current, at: 0) }
        return Menu {
            Picker("Category", selection: $item.category) {
                Text("None").tag(String?.none)
                ForEach(keys, id: \.self) { key in
                    Label(Item.categoryLabel(key), systemImage: Item.glyph(kind: item.kind, category: key))
                        .tag(String?.some(key))
                }
            }
        } label: {
            HStack(spacing: 10) {
                fieldIcon("tag")
                FieldLabel(text: "Category")
                Group {
                    if let current, !current.isEmpty {
                        Text(Item.categoryLabel(current)).foregroundStyle(AppBackground.ink)
                    } else {
                        AppBackground.fieldPrompt("None")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBackground.ink.opacity(0.35))
            }
            .padding(12)
            .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Category")
        .accessibilityValue(current.map(Item.categoryLabel) ?? "None")
    }

    private func optional(_ source: Binding<String?>) -> Binding<String> {
        Binding(
            get: { source.wrappedValue ?? "" },
            set: { source.wrappedValue = $0.isEmpty ? nil : $0 }
        )
    }
}

extension EnvironmentValues {
    /// Set by the detail while a saved card is edited, so a replaced or
    /// removed photo is only deleted from Storage once Done commits it.
    /// Drafts have none: nothing saved points at their pictures yet.
    @Entry var photoEdits: PhotoEdits? = nil
}

/// A form row: symbol, the field's name in a column of its own, then the
/// field. At accessibility sizes the name sits above, so the field keeps
/// the width to be read.
private struct LabeledField<Content: View>: View {
    let label: String
    let icon: String
    var top = false
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ label: String, icon: String, top: Bool = false, @ViewBuilder content: () -> Content) {
        self.label = label
        self.icon = icon
        self.top = top
        self.content = content()
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        fieldIcon(icon)
                        FieldLabel(text: label, fixed: false)
                    }
                    .accessibilityHidden(true)
                    content
                }
            } else {
                HStack(alignment: top ? .firstTextBaseline : .center, spacing: 10) {
                    fieldIcon(icon)
                    FieldLabel(text: label)
                        .accessibilityHidden(true)
                    content
                }
            }
        }
        .padding(12)
        .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
    }
}

/// A field's name, in a fixed column so every field's text starts on the
/// same line. The field carries it for VoiceOver.
private struct FieldLabel: View {
    let text: String
    var fixed = true
    @ScaledMetric(relativeTo: .subheadline) private var width = 74.0

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(AppBackground.secondaryInk)
            .lineLimit(1)
            .frame(width: fixed ? width : nil, alignment: .leading)
    }
}

/// Dimmed leading symbol, fixed-width so every field's text starts on the
/// same vertical line.
private func fieldIcon(_ name: String) -> some View {
    FieldIcon(name: name)
}

private struct FieldIcon: View {
    let name: String
    /// Grows with the symbol, or big type pushes it into the label.
    @ScaledMetric(relativeTo: .subheadline) private var width = 22.0

    var body: some View {
        Image(systemName: name)
            .font(.subheadline)
            .foregroundStyle(AppBackground.ink.opacity(0.35))
            .frame(width: width)
    }
}

/// "Add date" → date picker + clear, for the optional yyyy-MM-dd fields.
/// Opens and Closes bound each other, so a run can't close before it opens.
private struct OptionalDateRow: View {
    let label: String
    let icon: String
    @Binding var value: String?
    var earliest: String? = nil
    var latest: String? = nil

    private var range: ClosedRange<Date> {
        let lower = earliest.flatMap(DayString.date) ?? .distantPast
        let upper = latest.flatMap(DayString.date) ?? .distantFuture
        return lower...max(lower, upper)
    }

    var body: some View {
        HStack(spacing: 10) {
            fieldIcon(icon)
            // Same as the text fields' labels, so an empty date doesn't
            // read as a disabled one.
            FieldLabel(text: label)
            Spacer()
            if let value, let date = DayString.date(value) {
                DatePicker(
                    "",
                    selection: Binding(
                        get: { date },
                        set: { self.value = DayString.formatter.string(from: $0) }
                    ),
                    in: range,
                    displayedComponents: .date
                )
                .labelsHidden()
                .environment(\.timeZone, DayString.timeZone)
                Button {
                    Haptics.tap()
                    self.value = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppBackground.secondaryInk)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear date")
            } else {
                Button {
                    Haptics.tap()
                    // The other end's day when it's set: today could fall
                    // outside the run.
                    value = earliest ?? latest ?? DayString.today()
                } label: {
                    Label("Add date", systemImage: "calendar.badge.plus")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppBackground.secondaryInk)
            }
        }
        // Same filled row as the text fields, so nothing floats loose.
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))
    }
}

/// Add, replace or clear the cover. The picker is the system photo library;
/// the file lands in Storage and `image_url` so both phones (and the site)
/// see the same picture, then `ImageStore` keeps a local copy.
private struct ThumbnailField: View {
    @Bindable var item: Item
    @State private var pick: PhotosPickerItem?
    @State private var cameraOpen = false
    @State private var choosingFromPage = false
    @State private var uploading = false
    @State private var note: String?
    @Environment(\.photoEdits) private var photoEdits

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $pick, matching: .images) {
                    HStack(spacing: 12) {
                        thumb
                        if item.imageUrl == nil {
                            AppBackground.fieldPrompt("Add a photo")
                        } else {
                            Text("Change photo")
                        }
                        Spacer(minLength: 0)
                        if uploading {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(uploading)
                .accessibilityLabel(item.imageUrl == nil ? "Add a photo" : "Change photo")

                if let page = pageURL, !uploading {
                    Button {
                        Haptics.tap()
                        choosingFromPage = true
                    } label: {
                        Image(systemName: "photo.on.rectangle")
                            .font(.body)
                            .foregroundStyle(AppBackground.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pick a photo from the page")
                    .sheet(isPresented: $choosingFromPage) {
                        PagePhotoPicker(page: page, current: item.imageUrl) { url, colour in
                            note = nil
                            item.imageUrl = url.absoluteString
                            if let colour { item.colorHex = colour }
                        }
                    }
                }

                if UIImagePickerController.isSourceTypeAvailable(.camera), item.imageUrl == nil, !uploading {
                    Button {
                        Haptics.tap()
                        cameraOpen = true
                    } label: {
                        Image(systemName: "camera")
                            .font(.body)
                            .foregroundStyle(AppBackground.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Take a photo")
                }

                if item.imageUrl != nil, !uploading {
                    Button {
                        Haptics.tap()
                        Task { await clear() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(AppBackground.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove photo")
                }
            }
            .padding(12)
            .background(AppBackground.fill, in: .rect(cornerRadius: Radius.field, style: .continuous))

            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.warning)
            }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            pick = nil
            Task { await use(item) }
        }
        .sheet(isPresented: $cameraOpen) {
            CameraPicker { image in
                Task { await use(image) }
            }
            .ignoresSafeArea()
        }
    }

    /// The save's own web page, whose pictures can be picked from.
    private var pageURL: URL? {
        guard let url = item.url.flatMap(URL.init(string:)), url.scheme?.hasPrefix("http") == true
        else { return nil }
        return url
    }

    @ViewBuilder
    private var thumb: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
        if let raw = item.imageUrl, let url = URL(string: raw) {
            CachedImage(url: url, variant: .card) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    AppBackground.wash(0.12)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(shape)
        } else {
            shape.fill(AppBackground.wash(0.12))
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "plus")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppBackground.secondaryInk.opacity(0.6))
                }
        }
    }

    private func use(_ pick: PhotosPickerItem) async {
        guard let data = try? await pick.loadTransferable(type: Data.self) else {
            note = "Couldn\u{2019}t read that photo."
            return
        }
        await use(data.compressedImageForUpload())
    }

    private func use(_ image: UIImage) async {
        await use(image.compressedForUpload())
    }

    private func use(_ jpeg: Data?) async {
        guard let jpeg else {
            note = "Couldn\u{2019}t read that photo."
            return
        }
        uploading = true
        note = nil
        defer { uploading = false }
        do {
            let previous = item.imageUrl
            // Editing a saved card, the old picture stays put until Done.
            let url = try await ItemImageUpload.publish(jpeg, replacing: photoEdits == nil ? previous : nil)
            if let photoEdits, !photoEdits.add(url) { return }
            item.imageUrl = url
            if photoEdits == nil, let old = previous, old != url, let gone = URL(string: old) {
                ImageStore.evict(gone)
            }
        } catch {
            note = (error as? ItemImageError)?.errorDescription ?? SyncProblem(error).message
        }
    }

    private func clear() async {
        let previous = item.imageUrl
        item.imageUrl = nil
        note = nil
        // Editing a saved card, Done decides; a draft's can go now.
        if let previous, photoEdits == nil {
            await ItemImageUpload.remove(previous)
        }
    }
}
