import SwiftUI
import UIKit

/// The raw colours and mixes behind each theme, keyed by the theme's saved
/// name. The widget compiles this same file (it's a member of the widget
/// target too), so the home screen paints exactly what the app does; it
/// must not reach for anything app-only. `AppTheme` wraps it in the app.
struct ThemePalette: Sendable {
    /// The papers have dark type on a light page.
    let isLight: Bool
    /// The colour everything else is mixed from.
    let base: Color
    /// Logo, titles, and anything that used to be hardcoded white.
    let ink: Color
    /// Tint for controls: toolbar buttons, the selected tab, links.
    let accent: Color
    /// How much of a save's colour soaks into its card.
    let cardMix: Double
    /// How much of the ink quiet type keeps: dates, venues, counts.
    let secondaryStrength: Double
    /// The lift that separates a card from the page behind it: a mix
    /// toward the ink on dark themes, toward black on the papers.
    let cardLift: Double

    var cardLiftColor: Color { isLight ? .black : ink }

    /// The palette for a saved theme name. Retired names hand over to
    /// their nearest, and anything unknown falls back to midnight.
    static func named(_ name: String) -> ThemePalette {
        all[retired[name] ?? name] ?? all["midnight"]!
    }

    /// Themes that were dropped, and the one that took each one's place.
    static let retired = ["cream": "oat", "umber": "terracotta"]

    private static let all: [String: ThemePalette] = [
        // The signature blue, a step deeper on screen than in print.
        "midnight": dark(base: hex(0x0C169D).shifted(brightness: -0.12), ink: forestCream, accent: hex(0x97A4FF)),
        // Pure black wants a stronger pour so its cards don't go murky.
        "ink": dark(base: .black, ink: .white, accent: .white, cardMix: 0.30, cardLift: 0.07),
        "graphite": dark(base: hex(0x1F2023), ink: hex(0xF4F1EA), accent: hex(0xF4F1EA)),
        "petrol": dark(base: hex(0x0F4C4F), ink: forestCream, accent: hex(0x9EE3DA), secondary: 0.80),
        // Named Olive in the app; the saved name stays.
        "forest": dark(base: hex(0x323316), ink: forestCream, accent: forestCream),
        "wine": dark(base: hex(0x440015), ink: .white, accent: hex(0xFFA2B8)),
        "plum": dark(base: hex(0x2E1437), ink: .white, accent: hex(0xE0B8FF)),
        // The mid-tones already carry colour, so cards take a little less.
        "cobalt": dark(base: hex(0x365AA8), ink: hex(0xFAF8F0), accent: hex(0xD3DEFF), cardMix: 0.28, secondary: 0.90),
        "moss": dark(base: hex(0x465A37), ink: hex(0xFAF8F0), accent: hex(0xDCE8C8), cardMix: 0.28, secondary: 0.85),
        "terracotta": dark(base: hex(0x7C3520), ink: hex(0xFBEFE3), accent: hex(0xFFD3BF), cardMix: 0.28, secondary: 0.75),
        "oat": paper(base: hex(0xE3DDCF), ink: hex(0x3E2C14), accent: hex(0x9A3F16)),
        "stone": paper(base: hex(0xD9DCD6), ink: hex(0x0D0F0A), accent: hex(0x2B5A45)),
        "blush": paper(base: hex(0xEBDAD3), ink: hex(0x43201D), accent: hex(0x96334A)),
        "chalk": paper(base: hex(0xF4F3EF), ink: hex(0x16171A), accent: hex(0x0C169D)),
    ]

    /// Sampled from the olive print: the running figure and the "GO".
    static let forestCream = hex(0xF6E2B6)

    private static func hex(_ value: UInt32) -> Color { Color(paletteHex: value) }

    private static func dark(
        base: Color, ink: Color, accent: Color,
        cardMix: Double = 0.34, secondary: Double = 0.70, cardLift: Double = 0.06
    ) -> ThemePalette {
        ThemePalette(
            isLight: false, base: base, ink: ink, accent: accent,
            cardMix: cardMix, secondaryStrength: secondary, cardLift: cardLift
        )
    }

    /// The papers: a whisper of the save's colour, so they still read as
    /// paper, and a lighter lift.
    private static func paper(base: Color, ink: Color, accent: Color) -> ThemePalette {
        ThemePalette(
            isLight: true, base: base, ink: ink, accent: accent,
            cardMix: 0.16, secondaryStrength: 0.78, cardLift: 0.05
        )
    }
}

extension Color {
    /// A palette colour from its 0xRRGGBB value.
    init(paletteHex value: UInt32) {
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// Small HSB nudges off a base color.
    func shifted(hue dh: Double = 0, saturation ds: Double = 0, brightness db: Double = 0) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var nh = (Double(h) + dh).truncatingRemainder(dividingBy: 1)
        if nh < 0 { nh += 1 }
        return Color(
            hue: nh,
            saturation: min(max(Double(s) + ds, 0), 1),
            brightness: min(max(Double(b) + db, 0), 1),
            opacity: Double(a)
        )
    }
}
