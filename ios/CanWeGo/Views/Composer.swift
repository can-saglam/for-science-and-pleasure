import PhotosUI
import SwiftUI

/// The one way anything gets typed into the app: a single bar of glass
/// that gives under the finger. + on its left for a photo, the camera or
/// (where offered) a blank card, then the field, then the round send
/// button. An attached picture takes the +'s place: there's only ever
/// one, so there's nothing more to add.
/// Shared by the add page, where it's docked on the keyboard, and the
/// first-run's save page, so they are the same thing, not two things
/// that look alike.
///
/// While the field is empty a ticker of ideas stands in for the
/// placeholder, each one typed out from the caret, until they start
/// typing themselves. With a photo it holds still and asks for what
/// helps the read most: a name or a link.
struct Composer: View {
    @Binding var text: String
    @Binding var imageJPEG: Data?
    /// The parent is reading what was sent; the send button spins.
    var busy = false
    /// No connection: the send button becomes Save, which keeps the input
    /// to be finished later instead of reading it now.
    var offline = false
    /// Optional last item in the + menu: start a blank card by hand,
    /// skipping the parser. Nil hides it (the first-run page has no
    /// manual path).
    var onManual: (() -> Void)? = nil
    /// The add sheet opens with the keyboard up; the first-run page
    /// doesn't, so its own lede and picks stay in view.
    var focusOnAppear = false
    var onSend: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var photoItem: PhotosPickerItem?
    @State private var photoOpen = false
    @State private var cameraOpen = false
    @State private var tickerIndex = 0
    @State private var previewOpen = false
    /// A library pick that couldn't be read, said over the bar.
    @State private var photoNote: String?

    /// What the empty field suggests. Kept under ~30 characters so each
    /// fits on one line.
    static let prompts = [
        "An exhibition, a restaurant, a link…",
        "The gig you want to go to this year",
        "A restaurant off Instagram",
        "An exhibition closing soon",
        "A Dice, RA or Songkick page",
        "The bakery from that TikTok",
        "A play, a talk, a market",
        "Somewhere from Google Maps",
        "A film\u{2019}s last screening",
        "That bar a friend swears by",
    ]

    /// The + button's side, the bar's height on one line, and its corners:
    /// a capsule on one line, a rounded card as the text grows.
    private static let control: CGFloat = 40
    /// The attached photo, a tile atop the bar: inset 10pt, so its corner
    /// follows the bar's (24 − 10).
    private static let thumb: CGFloat = 72
    private static let thumbInset: CGFloat = 10
    private static let thumbCorner: CGFloat = Radius.compactCard
    private static let height: CGFloat = 48
    private static let corner: CGFloat = Radius.panel
    /// Where the text starts, from the bar's leading edge.
    private static let inset: CGFloat = 46

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || imageJPEG != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let photoNote {
                Text(photoNote)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.warning)
                    .padding(.leading, Self.inset)
                    .transition(.opacity)
            }
            field
        }
        .animation(.snappy, value: busy)
        .animation(.snappy, value: offline)
        .animation(.snappy, value: photoNote)
        .animation(.snappy, value: imageJPEG != nil)
        // Sending puts the keyboard away so the result has the room.
        .onChange(of: busy) { _, now in if now { focused = false } }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
        .onChange(of: imageJPEG) { _, image in
            guard image != nil else { return }
            photoNote = nil
            // Picked or taken: the keyboard comes up for a name, a beat
            // after the picker or camera has gone.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                focused = true
            }
        }
        .task {
            guard focusOnAppear else { return }
            // Focus set while the sheet is still sliding up can be dropped.
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
        .photosPicker(isPresented: $photoOpen, selection: $photoItem, matching: .images)
        .fullScreenCover(isPresented: $previewOpen) {
            if let image = imageJPEG.flatMap(UIImage.init(data:)) {
                PhotoPreview(image: image) { previewOpen = false }
            }
        }
        .fullScreenCover(isPresented: $cameraOpen) {
            CameraPicker { image in
                withAnimation(.snappy) {
                    imageJPEG = image.compressedForUpload()
                }
            }
            .ignoresSafeArea()
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                photoOpen = true
            } label: {
                Label("Photo library", systemImage: "photo")
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    cameraOpen = true
                } label: {
                    Label("Camera", systemImage: "camera")
                }
            }
            if let onManual {
                Button(action: onManual) {
                    Label("Fill it in yourself", systemImage: "rectangle.and.pencil.and.ellipsis")
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AppBackground.ink)
                .frame(width: Self.control, height: Self.control)
                .contentShape(.circle)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("More ways to add")
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A picture opens the bar into a card: the photo on top, the
            // line for its name underneath.
            if let image = imageJPEG.flatMap(UIImage.init(data:)) {
                attachedThumbnail(image)
                    .padding([.top, .leading], Self.thumbInset)
            }
            HStack(alignment: .bottom, spacing: 2) {
                if imageJPEG == nil {
                    moreMenu
                        .transition(.opacity)
                        .padding(.leading, 4)
                        .padding(.bottom, 4)
                }

                TextField("", text: $text, axis: .vertical)
                    .foregroundStyle(AppBackground.ink)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)
                    .submitLabel(.send)
                    .focused($focused)
                    // A vertical field takes Return as a new line and never
                    // submits, so a typed one is caught here and sends.
                    // Pasted lines stay.
                    .onChange(of: text) { old, new in
                        guard new.count == old.count + 1,
                              new.count(where: \.isNewline) == old.count(where: \.isNewline) + 1
                        else { return }
                        text = old
                        if canSend && !busy { send() }
                    }
                    .accessibilityLabel(imageJPEG == nil ? "Link or name" : "Name or link for the photo")
                    .background(alignment: .topLeading) {
                        if text.isEmpty, imageJPEG != nil {
                            // Still, not typed out: there's a photo to look at.
                            Text("Add a name or link")
                                .foregroundStyle(AppBackground.ink.opacity(0.6))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .transition(.opacity)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        } else if text.isEmpty {
                            let prompt = Self.prompts[tickerIndex % Self.prompts.count]
                            Text(prompt)
                                .foregroundStyle(AppBackground.ink.opacity(0.6))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .id(tickerIndex)
                                // The old idea fades and the next is typed
                                // in its place: the field suggesting what
                                // to write, the way it would be written.
                                .transition(reduceMotion ? .opacity : AnyTransition(TypedTransition(letters: prompt.count)))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .task {
                        while !Task.isCancelled {
                            try? await Task.sleep(for: .seconds(3.2))
                            guard text.isEmpty, imageJPEG == nil else { continue }
                            // The transition keeps its own time; this only
                            // says the change is an animated one.
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                                tickerIndex += 1
                            }
                        }
                    }
                    .padding(.vertical, 13)
                    .padding(.leading, imageJPEG == nil ? 0 : Self.thumbInset + 2)

                sendButton
                    .padding(.leading, 6)
                    .padding(.bottom, 9)
                    .padding(.trailing, 9)
            }
        }
        .frame(minHeight: Self.height)
        // Anywhere on the bar counts as the field.
        .contentShape(.rect(cornerRadius: Self.corner, style: .continuous))
        .onTapGesture { focused = true }
        // Glass that answers a touch: it swells and catches the light
        // under the finger, then settles.
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Self.corner, style: .continuous))
    }

    private func send() {
        Haptics.tap()
        photoNote = nil
        onSend()
    }

    private var sendButton: some View {
        Button(action: send) {
            Group {
                if offline {
                    // The spinner sits over the hidden label, so the pill
                    // keeps its width while the draft is made.
                    Text("Save")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .opacity(busy ? 0 : 1)
                        .overlay { if busy { sendSpinner } }
                } else if busy {
                    sendSpinner.frame(width: 30)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 30)
                }
            }
            .frame(minHeight: 30)
            // Lit (white, dark glyph) whenever there's something to send,
            // including while it's being sent, so the spinner stays
            // dark-on-white in every theme.
            .foregroundStyle(
                canSend
                    ? AnyShapeStyle(AppBackground.onProminent)
                    : AnyShapeStyle(AppBackground.tertiaryInk)
            )
            .background(
                Capsule().fill(canSend
                    ? AppBackground.prominent.opacity(0.92)
                    : AppBackground.wash(0.16))
            )
            // On cream the lit white disc sits on a near-white field; a
            // hairline gives it an edge.
            .overlay(
                Capsule().strokeBorder(
                    AppBackground.ink.opacity(
                        canSend && AppBackground.theme.isLight ? 0.22 : 0),
                    lineWidth: 1)
            )
            // A 44pt target around the 30pt disc, same look.
            .padding(7)
            .contentShape(.rect)
            .padding(-7)
        }
        .buttonStyle(.plain)
        .disabled(busy || !canSend)
        .accessibilityLabel(offline ? "Save for later" : "Add something")
    }

    private var sendSpinner: some View {
        ProgressView()
            .controlSize(.small)
            .tint(AppBackground.onProminent)
    }

    /// The attached picture, with a × in its corner. A tap shows it whole.
    private func attachedThumbnail(_ image: UIImage) -> some View {
        Button {
            Haptics.tap()
            previewOpen = true
        } label: {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: Self.thumb, height: Self.thumb)
                .clipShape(.rect(cornerRadius: Self.thumbCorner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Self.thumbCorner, style: .continuous)
                        .strokeBorder(AppBackground.quaternaryInk, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("Photo")
        .accessibilityHint("Shows it full screen")
        .accessibilityAction(named: "Remove photo") { removePhoto() }
        .overlay(alignment: .topTrailing) {
            Button(action: removePhoto) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(.ultraThinMaterial, in: .circle)
                    .environment(\.colorScheme, .dark)
                    .padding(5)
                    // A 44pt target in the photo's corner.
                    .frame(width: 44, height: 44, alignment: .topTrailing)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityHidden(true)
        }
        .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
    }

    private func removePhoto() {
        Haptics.tap()
        withAnimation(.snappy) {
            imageJPEG = nil
            photoItem = nil
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        photoNote = nil
        guard let data = try? await item.loadTransferable(type: Data.self),
              let jpeg = data.compressedImageForUpload()
        else {
            photoItem = nil
            photoNote = "Couldn\u{2019}t read that photo."
            return
        }
        withAnimation(.snappy) {
            imageJPEG = jpeg
        }
    }
}

/// The attached photo whole, on black: a look to check it's the right
/// one. A tap anywhere, the ×, or a swipe down puts it away.
private struct PhotoPreview: View {
    let image: UIImage
    let close: () -> Void

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .contentShape(.rect)
            .onTapGesture(perform: close)
            .gesture(DragGesture(minimumDistance: 30).onEnded { if $0.translation.height > 80 { close() } })
            .overlay(alignment: .topTrailing) {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .padding(20)
                .accessibilityLabel("Close")
            }
            .accessibilityElement(children: .contain)
            .statusBarHidden()
    }
}
