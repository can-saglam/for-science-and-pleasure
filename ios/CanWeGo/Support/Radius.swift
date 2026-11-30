import SwiftUI

/// Corner radii. Every rounded rectangle takes one of these, always with
/// `style: .continuous`. Pills and round buttons use `.capsule` and
/// `.circle` instead of a radius, so they stay round at any size.
enum Radius {
    /// Badges, thumbnails, small swatches.
    static let small: CGFloat = 8
    /// Inset fields, inputs and the chips that sit among them.
    static let field: CGFloat = 12
    /// A compact card in the list, and photos sized to sit beside one.
    static let compactCard: CGFloat = 14
    /// Cards, slabs and photos.
    static let card: CGFloat = 18
    /// Large panels: the pass, the composer, the paywall's plan cards.
    static let panel: CGFloat = 24
}
