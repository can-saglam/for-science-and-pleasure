import SwiftUI
import UIKit

/// The share actions, the same in the details' menu and a card's
/// long-press: the save sent as a link that opens it ready to save, and the
/// page's own link copied (or a map without one).
struct ShareMenuItems: View {
    let item: Item
    /// Nil where the paper plane already sits beside the menu.
    var send: (() -> Void)?

    var body: some View {
        if let send {
            Button {
                Haptics.tap()
                send()
            } label: {
                Label("Share with a friend", systemImage: "square.and.arrow.up")
            }
        }
        if let url = item.shareURL {
            let page = item.sharesPage
            Button {
                UIPasteboard.general.url = url
                Copied.confirm(page ? "Link copied" : "Map link copied")
            } label: {
                Label(page ? "Copy link" : "Copy map link", systemImage: "doc.on.doc")
            }
        }
    }
}

/// A copy, acknowledged: the menu it came from has already closed, so it's
/// felt and, with VoiceOver, spoken.
enum Copied {
    @MainActor
    static func confirm(_ spoken: String) {
        Haptics.success()
        // After the menu has gone: VoiceOver drops an announcement made
        // while focus is still moving back to the screen.
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            AccessibilityNotification.Announcement(spoken).post()
        }
    }
}

/// What goes to the share sheet, wrapped so a sheet can be driven by it.
struct ShareItems: Identifiable {
    let id = UUID()
    let items: [Any]

    /// The save as a link that opens it, here or on the web. Without a
    /// connection to make one, the page's own link (or a map) goes instead.
    /// Picks up a link already on its way (`SaveLink.prefetch`).
    @MainActor
    static func sending(_ item: Item) async -> ShareItems {
        var made = SaveLink.ready(for: item)
        if made == nil { made = try? await SaveLink.prefetch(item).value }
        guard let link = made ?? item.shareURL else {
            return ShareItems(items: [item.shareMessage])
        }
        return ShareItems(items: [AlongsideLink(text: item.shareMessage), link])
    }
}

/// The share sheet for a save, opened at once: while the link is still
/// being made it spins, and the system sheet takes over when it's ready.
/// For shares started from a menu, which has closed before the link exists.
struct ShareSaveSheet: View {
    let item: Item
    @State private var outgoing: ShareItems?

    var body: some View {
        Group {
            if let outgoing {
                ActivitySheet(items: outgoing.items)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Making a link")
            }
        }
        .task {
            if outgoing == nil { outgoing = await ShareItems.sending(item) }
        }
    }
}

/// The text that goes with a link to a chat or a mail. Copy leaves it out:
/// with it on the clipboard, a paste into Safari's address bar is the text,
/// and Safari searches for it instead of opening the link.
private final class AlongsideLink: NSObject, UIActivityItemSource {
    let text: String

    init(text: String) { self.text = text }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }

    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? {
        type == .copyToPasteboard ? nil : text
    }
}

/// `UIActivityViewController` in a sheet — `ShareLink` wants its payload at
/// build time, and a save link is made on demand.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    var excluded: [UIActivity.ActivityType] = []
    /// Called with true once something was actually sent or saved.
    var completed: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.excludedActivityTypes = excluded
        if let completed {
            controller.completionWithItemsHandler = { _, done, _, _ in completed(done) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
