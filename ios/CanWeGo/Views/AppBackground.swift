import SwiftUI

// MARK: - Themes

/// Fourteen moods, one app. The deep set: the signature midnight blue, a
/// pure black and its softer graphite, a petrol teal, a dark olive, a deep
/// wine red, a plum. The mid-tones from the print sheet: cobalt, moss,
/// terracotta. And four papers for daylight — oat, stone, blush and a
/// near-white chalk. Each theme derives its whole palette — tab shades,
/// sheet depth, card lift — from one base color, so everything stays
/// tuned. Declared in picker order.
enum AppTheme: String, CaseIterable, Identifiable {
    case midnight
    case ink
    case graphite
    case petrol
    /// Named Olive: the colour is an olive, and moss is the green. The raw
    /// value stays, since it is what people's phones have saved.
    case forest
    case wine
    case plum
    case cobalt
    case moss
    case terracotta
    case oat
    case stone
    case blush
    case chalk

    var id: String { rawValue }

    var name: String {
        switch self {
        case .midnight: "Midnight Blue"
        case .cobalt: "Cobalt"
        case .ink: "Pure Black"
        case .graphite: "Graphite"
        case .petrol: "Petrol"
        case .forest: "Olive"
        case .plum: "Plum"
        case .chalk: "Chalk"
        case .moss: "Moss"
        case .terracotta: "Terracotta"
        case .wine: "Wine Red"
        case .oat: "Oat"
        case .stone: "Stone"
        case .blush: "Blush"
        }
    }

    /// The papers — oat, stone, blush and chalk — are light pages with
    /// dark type; everything else is a dark base.
    var isLight: Bool { palette.isLight }

    /// The raw colours and mixes, shared with the widget.
    var palette: ThemePalette { .named(rawValue) }

    /// Cobalt, moss and terracotta sit between the deep bases and the
    /// papers: dark enough for light type, light enough that a few mixes
    /// need a gentler hand.
    var isMidTone: Bool {
        switch self {
        case .cobalt, .moss, .terracotta: true
        default: false
        }
    }

    var colorScheme: ColorScheme { isLight ? .light : .dark }

    /// Logo, titles, and anything that used to be hardcoded white.
    /// Midnight, petrol and forest print in the warm cream of the olive
    /// reference; terracotta in a warmer shell; cobalt and moss in a soft
    /// white; graphite in a warm one; stone and chalk flip to near-black,
    /// oat to a dark brown, blush to a deep maroon; ink, wine and plum
    /// stay white.
    var ink: Color { palette.ink }

    /// The color everything else is mixed from.
    var base: Color { palette.base }

    /// The matching alternate home-screen icon; nil means the primary
    /// (midnight blue) icon.
    var iconName: String? {
        switch self {
        case .midnight: nil
        case .cobalt: "AppIconCobalt"
        case .ink: "AppIconInk"
        case .graphite: "AppIconGraphite"
        case .plum: "AppIconPlum"
        case .chalk: "AppIconChalk"
        case .petrol: "AppIconPetrol"
        case .forest: "AppIconForest"
        case .moss: "AppIconMoss"
        case .terracotta: "AppIconTerracotta"
        case .wine: "AppIconWine"
        case .oat: "AppIconOat"
        case .stone: "AppIconStone"
        case .blush: "AppIconBlush"
        }
    }

    /// A small copy of the home-screen icon as a plain image asset, for
    /// showing the icon inside the app (icon sets can't be loaded).
    var iconPreviewName: String {
        switch self {
        case .midnight: "IconPreviewMidnight"
        case .cobalt: "IconPreviewCobalt"
        case .ink: "IconPreviewInk"
        case .graphite: "IconPreviewGraphite"
        case .plum: "IconPreviewPlum"
        case .chalk: "IconPreviewChalk"
        case .petrol: "IconPreviewPetrol"
        case .forest: "IconPreviewForest"
        case .moss: "IconPreviewMoss"
        case .terracotta: "IconPreviewTerracotta"
        case .wine: "IconPreviewWine"
        case .oat: "IconPreviewOat"
        case .stone: "IconPreviewStone"
        case .blush: "IconPreviewBlush"
        }
    }

    /// Tint for controls: toolbar buttons, the selected tab, links. The
    /// mid-tones and petrol lift a pale wash of their own hue, like
    /// midnight's periwinkle. Each paper has a deep colour of its own — a
    /// rust, a pine, a rose, and the signature blue on chalk — dark enough
    /// to hold 4.5:1 on its page.
    var accent: Color { palette.accent }

    /// Accents that are just the theme's ink or a near-white — nothing
    /// to deepen into a swipe fill.
    var accentIsNeutral: Bool {
        switch self {
        case .ink, .graphite, .forest: true
        default: false
        }
    }

    /// How much of an item's color soaks into its card. Pure black needs a
    /// slightly stronger pour to keep cards from going murky; the papers
    /// want a whisper so they still read as paper; the mid-tones already
    /// carry colour, so a little less.
    var cardAccentMix: Double { palette.cardMix }

    /// How much of the ink quiet type keeps: dates, venues, counts. Each
    /// is the least that holds 4.5:1 on every page shade of its theme; a
    /// card whose save colour would fall short darkens instead
    /// (`AppBackground.readable`).
    var secondaryStrength: Double { palette.secondaryStrength }

    /// The lift that separates a card from the page behind it. Dark
    /// themes mix in their ink (white, or forest's cream); the papers mix
    /// in black so cards sit *on* the page instead of bleaching out.
    /// (Lifting them toward white was tried: a photo fading into a pale
    /// card passes through a grey haze that the darker card hides.)
    var cardLiftColor: Color { palette.cardLiftColor }

    var cardLiftAmount: Double { palette.cardLift }
}

/// The chosen theme, persisted in the App Group so the share extension
/// paints the same color the moment it opens.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var current: AppTheme {
        didSet {
            guard persistChanges else { return }
            persist(current)
        }
    }

    /// `preferredColorScheme` / window traits. Updated only when a
    /// choice is committed, so scrubbing the onboarding carousel can
    /// repaint SwiftUI colours without a UIKit trait rebuild mid-gesture.
    private(set) var scheme: AppTheme

    /// Increase Contrast: quiet type goes to full ink and cards aim higher.
    private(set) var highContrast = UIAccessibility.isDarkerSystemColorsEnabled

    /// When false, `current` is a live preview only — no disk, widgets,
    /// or window-style flip. The onboarding slider uses this so a swipe
    /// does not stall on `WidgetCenter.reloadAllTimelines`.
    private var persistChanges = true

    private func persist(_ theme: AppTheme) {
        defaults?.set(theme.rawValue, forKey: "appTheme")
        scheme = theme
        applyInterfaceStyle()
        #if !APP_EXTENSION
        WidgetStore.writeTheme(theme)
        #endif
    }

    /// Paint `theme` without the persist side-effects. Call `commit()`
    /// when the gesture settles.
    func preview(_ theme: AppTheme) {
        guard theme != current else { return }
        persistChanges = false
        current = theme
        persistChanges = true
    }

    /// Write whatever `preview` left unsaved. No-op if traits already
    /// match the live theme.
    func commit() {
        guard scheme != current else { return }
        persist(current)
    }

    private let defaults = UserDefaults(suiteName: SharedInbox.groupID)

    private init() {
        // CWG_THEME env var lets simulator runs pin a theme for screenshots.
        let stored = ProcessInfo.processInfo.environment["CWG_THEME"]
            ?? defaults?.string(forKey: "appTheme")
        // Retired themes hand over to their nearest: cream to oat, umber to
        // terracotta (saved, and its icon swapped on the next background).
        let initial = stored.flatMap(AppTheme.init(rawValue:))
            ?? (stored == nil ? Self.firstRun : Self.successor(of: stored))
        current = initial
        scheme = initial
        if stored == "umber", ProcessInfo.processInfo.environment["CWG_THEME"] == nil {
            defaults?.set(initial.rawValue, forKey: "appTheme")
            defaults?.set(true, forKey: "iconSyncPending")
        }
        // After the singleton is live — doing this inline re-enters
        // `shared` mid-init and traps. `writeTheme` used to read
        // `ThemeStore.shared` from here and crashed launch on device.
        applyInterfaceStyle()
        #if !APP_EXTENSION
        let theme = current
        DispatchQueue.main.async {
            WidgetStore.writeTheme(theme)
        }
        #endif
        NotificationCenter.default.addObserver(
            forName: UIAccessibility.darkerSystemColorsStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.highContrast = UIAccessibility.isDarkerSystemColorsEnabled
        }
    }

    /// A user-chosen switch. Every window cross-dissolves as one picture:
    /// SwiftUI's colours, the UIKit trait flip and the tint all land under
    /// a single fade, instead of rows re-tinting one after another while
    /// the layout animates underneath. Given an `origin` (a tile in The
    /// look, in window points), the new theme opens in a circle from there
    /// instead; Reduce Motion keeps the fade.
    func select(_ theme: AppTheme, revealingFrom origin: CGPoint? = nil) {
        guard theme != current else { return }
        #if !APP_EXTENSION
        // The trait flip goes inside the fade, synchronously: this is a
        // user action (never inside `body`), and left to the async path
        // it would land a frame after the SwiftUI colours, so UIKit-owned
        // surfaces — menus, glass, field placeholders — would hard-cut.
        let style: UIUserInterfaceStyle = theme.isLight ? .light : .dark
        let ink = UIColor(theme.ink)
        let flip = {
            for window in Self.windows {
                window.overrideUserInterfaceStyle = style
                window.tintColor = ink
            }
        }
        if let origin, !UIAccessibility.isReduceMotionEnabled,
           Self.reveal(from: origin, change: { flip(); self.current = theme }) {
            settlesAt = .now + Motion.themeReveal
            return
        }
        for window in Self.windows {
            UIView.transition(
                with: window,
                duration: Motion.themeFade,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: flip
            )
        }
        settlesAt = .now + Motion.themeFade
        #endif
        current = theme
    }

    #if !APP_EXTENSION
    /// When the last switch's transition ends; the icon swap waits for it.
    @ObservationIgnored private var settlesAt = Date.distantPast

    /// The old theme as a picture over the window, with a hole that grows
    /// from `origin` until the new theme underneath shows everywhere.
    /// Sheets live in the same window, so one picture covers them too.
    /// False when there was nothing to photograph; the caller fades then.
    private static func reveal(from origin: CGPoint, change: () -> Void) -> Bool {
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first,
              let cover = window.snapshotView(afterScreenUpdates: false)
        else { return false }
        // A second pick mid-reveal photographs the first one in flight,
        // then drops it, so the change of mind carries on from what shows.
        for old in window.subviews where old.tag == revealTag {
            old.removeFromSuperview()
        }
        let bounds = window.bounds
        cover.frame = bounds
        cover.tag = revealTag
        cover.isUserInteractionEnabled = false
        window.addSubview(cover)
        change()

        let reach = [
            CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY), CGPoint(x: bounds.maxX, y: bounds.maxY),
        ].map { hypot($0.x - origin.x, $0.y - origin.y) }.max() ?? 0
        // The screen minus a circle: even-odd leaves the circle empty.
        func hole(_ radius: CGFloat) -> CGPath {
            let path = UIBezierPath(rect: bounds)
            path.append(UIBezierPath(ovalIn: CGRect(
                x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2
            )))
            return path.cgPath
        }
        let mask = CAShapeLayer()
        mask.fillRule = .evenOdd
        mask.path = hole(reach + 1)
        cover.layer.mask = mask

        CATransaction.begin()
        CATransaction.setCompletionBlock { cover.removeFromSuperview() }
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = hole(0.5)
        grow.toValue = hole(reach + 1)
        grow.duration = Motion.themeReveal
        grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mask.add(grow, forKey: "reveal")
        CATransaction.commit()
        return true
    }

    private static let revealTag = 0x7E7E
    #endif

    /// UIKit pickers, menus and glass follow the *window* style, not
    /// SwiftUI's `preferredColorScheme`. The papers are light; everything else
    /// stays dark — otherwise a Light system setting paints black
    /// "Google Maps" on a dark row. Always hops to the next turn so a
    /// trait change never lands inside `body` or `dispatch_once`.
    func applyInterfaceStyle() {
        #if !APP_EXTENSION
        let style: UIUserInterfaceStyle = current.isLight ? .light : .dark
        let ink = UIColor(current.ink)
        DispatchQueue.main.async {
            for window in Self.windows {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
                window.tintColor = ink
            }
        }
        #endif
    }

    /// Flips the home-screen icon to match the theme. Safe to call often:
    /// it does nothing when the icon already matches, and the system
    /// refuses the change while the app isn't active, so callers run it
    /// at moments the app is (leaving The look, Settings closing). Not
    /// per pick: iOS raises its alert on every change.
    func syncAppIcon() {
        #if !APP_EXTENSION
        let wanted = current.iconName
        guard UIApplication.shared.supportsAlternateIcons,
              UIApplication.shared.alternateIconName != wanted
        else { return }
        UIApplication.shared.setAlternateIconName(wanted)
        #endif
    }

    /// The theme pick fades or reveals the window. Changing the icon in
    /// the middle of that makes iOS lay out its "icon changed" alert
    /// against a window that's still mid-transition, and the icon in
    /// the alert lands with the wrong padding. Wait until it's done.
    func syncAppIconWhenSettled() {
        #if !APP_EXTENSION
        iconSyncItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncAppIcon()
        }
        iconSyncItem = item
        let wait = max(0, settlesAt.timeIntervalSinceNow) + 0.1
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
        #endif
    }

    #if !APP_EXTENSION
    private var iconSyncItem: DispatchWorkItem?
    #endif

    /// A fresh install opens on the paper or the midnight the first run
    /// will pick from the system appearance (`preselectTheme`), the same
    /// pair the launch screen's `LaunchBackground` follows, so nothing
    /// flashes between the launch screen and the first page.
    private static var firstRun: AppTheme {
        UITraitCollection.current.userInterfaceStyle == .light ? .oat : .midnight
    }

    static func successor(of retired: String?) -> AppTheme {
        retired.flatMap { ThemePalette.retired[$0] }.flatMap(AppTheme.init(rawValue:)) ?? .midnight
    }

    /// Has a theme ever been chosen on this device? False on a fresh
    /// install, when the first run picks one from the system appearance.
    var hasStoredChoice: Bool { defaults?.string(forKey: "appTheme") != nil }

    /// The home-screen icon swap raises a system alert whenever the app is
    /// in the foreground. The first run ends on the library, not on that
    /// alert: it books the swap and `RootGate` performs it the next time
    /// the app goes to the background, where iOS changes the icon quietly.
    func deferIconSync() {
        defaults?.set(true, forKey: "iconSyncPending")
    }

    func syncAppIconIfPending() {
        guard defaults?.bool(forKey: "iconSyncPending") == true else { return }
        defaults?.removeObject(forKey: "iconSyncPending")
        syncAppIcon()
    }

    #if !APP_EXTENSION
    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
    }
    #endif
}

// MARK: - Derived palette

/// Every screen sits on a slightly different shade of the theme base, so
/// tabs feel distinct without shouting. Dark themes keep light text;
/// the papers flip the ink dark.
enum AppBackground {
    static var theme: AppTheme { ThemeStore.shared.current }

    /// The whole palette derives from this — cards and tab shades follow.
    static var base: Color { theme.base }

    /// Control accent for the current theme.
    static var accent: Color { theme.accent }

    /// A switch's track when on. The knob is always white, so the dark
    /// themes' pale accents (white itself on ink) would swallow it: they
    /// sink the accent halfway into the page, keeping its hue. The papers'
    /// accents are deep already.
    static var toggleTint: Color { theme.isLight ? accent : accent.mix(with: base, by: 0.45) }

    /// Logo and primary marks — cream on midnight and forest, dark on the papers, white elsewhere.
    static var ink: Color { theme.ink }

    /// Quiet type: dates, notes, legends. The theme's own ink, faded only
    /// as far as small type still reads (4.5:1); the system grey was a cool
    /// blue-grey on warm pages and fell under 3:1 on the mid-tones. Full
    /// ink with Increase Contrast.
    static var secondaryInk: Color {
        ink.opacity(ThemeStore.shared.highContrast ? 1 : theme.secondaryStrength)
    }

    /// Hints, counts, disabled labels: a clear step below secondary. With
    /// Increase Contrast it rises to secondary's usual strength, so it
    /// still reads as the quieter of the two.
    static var tertiaryInk: Color {
        ink.opacity(ThemeStore.shared.highContrast ? theme.secondaryStrength : 0.45)
    }

    /// Outlines and empty marks: a dashed ring, an unpicked swatch, the
    /// rim of a thumbnail. Doubles with Increase Contrast.
    static var quaternaryInk: Color {
        ink.opacity(ThemeStore.shared.highContrast ? 0.4 : 0.2)
    }

    /// The recess behind inset fields, chips and rows.
    static var fill: Color { wash(0.07) }

    /// Strokes and dividers.
    static var hairline: Color { ink.opacity(0.12) }

    /// A card fill quiet type still reads on. A save colour light enough to
    /// drop `secondaryInk` under 4.5:1 (7:1 with Increase Contrast) moves
    /// toward black, or toward white on the papers, only as far as it takes,
    /// so it keeps its hue.
    static func readable(_ fill: Color) -> Color {
        let high = ThemeStore.shared.highContrast
        let key = ReadableKey(fill: fill, theme: theme, high: high)
        readableLock.lock()
        defer { readableLock.unlock() }
        if let hit = readableCache[key] { return hit }

        let target = high ? 7.1 : 4.6
        let strength = high ? 1 : theme.secondaryStrength
        let toward: Color = theme.isLight ? .white : .black
        let reads = { (card: Color) in Contrast.ratio(ink, opacity: strength, over: card) >= target }
        var result = fill
        if !reads(fill) {
            var short = 0.0, enough = 1.0
            for _ in 0..<10 {
                let mid = (short + enough) / 2
                if reads(fill.mix(with: toward, by: mid)) { enough = mid } else { short = mid }
            }
            result = fill.mix(with: toward, by: enough)
        }
        readableCache[key] = result
        return result
    }

    private struct ReadableKey: Hashable {
        let fill: Color
        let theme: AppTheme
        let high: Bool
    }
    private static var readableCache: [ReadableKey: Color] = [:]
    private static let readableLock = NSLock()

    /// Placeholder ink. The system grey disappears into the paper themes.
    static func fieldPrompt(_ title: String) -> Text {
        Text(title).foregroundStyle(secondaryInk)
    }

    /// The fill of a prominent pill or glass button: white on every theme,
    /// named so a theme can change it in one place.
    static var prominent: Color { .white }
    /// Card badges, folded into the card colour where they're drawn:
    /// "Nearby" and the closing-soon countdown.
    static var nearbyTint: Color { .green }
    static var urgentTint: Color { .red }

    /// Label on a white (or near-white) prominent glass pill.
    /// The papers print their ink; dark themes print the page colour.
    static var onProminent: Color { theme.isLight ? ink : base }

    /// Warnings, error notes, duplicate notices. System orange reads on the
    /// dark pages but sits at ~1.5:1 on the papers, so they deepen it to
    /// a burnt orange; on terracotta's orange-red it goes paler to stay
    /// distinct.
    static var warning: Color {
        if theme.isLight { return Color(red: 0.62, green: 0.32, blue: 0) }
        if theme == .terracotta { return Color(red: 1.0, green: 0.82, blue: 0.50) }
        return .orange
    }

    /// Destructive rows and urgent copy. Deeper on the papers (system red
    /// is under 3:1 there); on wine, system red melts into the page, so it
    /// lifts toward the theme's pink; terracotta is itself a red, so it
    /// goes paler still; the other mid-tones lift it a touch, so it stays
    /// legible against a coloured page.
    static var destructive: Color {
        if theme.isLight { return Color(red: 0.72, green: 0.10, blue: 0.14) }
        if theme == .wine { return Color(red: 1.0, green: 0.47, blue: 0.53) }
        if theme == .terracotta { return Color(red: 1.0, green: 0.74, blue: 0.72) }
        if theme.isMidTone { return Color(red: 1.0, green: 0.55, blue: 0.55) }
        return .red
    }

    /// A hairline wash for inset rows and fields. White on dark pages,
    /// dark on the papers, so the same 8% still reads as a recess.
    static func wash(_ opacity: Double) -> Color {
        ink.opacity(opacity)
    }

    /// A touch toward teal, and brighter: out on the town. The papers keep
    /// their pages on the one shade the drawers use — the tab tints read
    /// as dirt on a light page. The mid-tones skip the brightening: their
    /// ink only just holds 4.5:1 on the base as it is.
    static var places: Color {
        if theme.isLight { return sheet }
        return base.shifted(hue: -0.020, brightness: theme.isMidTone ? 0 : 0.045)
    }
    /// A touch toward violet.
    static var library: Color {
        theme.isLight ? sheet : base.shifted(hue: 0.018, brightness: 0.02)
    }
    /// Sheets sit slightly deeper than the pages behind them.
    static var sheet: Color {
        if theme.isLight { return base.shifted(brightness: -0.035) }
        return theme == .ink ? base.shifted(brightness: 0.03) : base.shifted(brightness: -0.045)
    }

    // MARK: Swipe action fills

    /// Stock green/red swipe buttons clashed with every theme, so these
    /// derive from the palette. Deepened accent — dark enough that the
    /// system's white label stays readable. Themes whose accent is just
    /// their ink use charcoal instead.
    static var swipeDone: Color {
        theme.accentIsNeutral
            ? Color(white: 0.24)
            : accent.mix(with: .black, by: 0.4)
    }
    /// Red pulled toward the base: still unmistakably destructive, but
    /// speaking the theme's tone rather than shouting over it. The
    /// mid-tones take less base so the red doesn't go muddy.
    static var swipeDelete: Color {
        let pull = theme.isLight ? 0.15 : (theme.isMidTone ? 0.25 : 0.4)
        return Color(red: 0.85, green: 0.16, blue: 0.22).mix(with: base, by: pull)
    }
    /// A quiet lift off the base for the non-committal "put back". The
    /// system draws swipe labels white, so the papers use a mid grey
    /// rather than a darker paper that would leave white type at 1.4:1;
    /// the mid-tones lift less, since they start brighter.
    static var swipePutBack: Color {
        if theme.isLight { return Color(white: 0.45) }
        return base.shifted(brightness: theme.isMidTone ? 0.10 : 0.18)
    }
}

/// WCAG 2 contrast, for colours the palette mixes at run time.
enum Contrast {
    /// `ink` at `opacity` laid over an opaque `background`.
    static func ratio(_ ink: Color, opacity: Double, over background: Color) -> Double {
        let env = EnvironmentValues()
        let fg = ink.resolve(in: env), bg = background.resolve(in: env)
        let a = Float(opacity) * fg.opacity
        func blend(_ f: Float, _ b: Float) -> Float { f * a + b * (1 - a) }
        let top = luminance(blend(fg.red, bg.red), blend(fg.green, bg.green), blend(fg.blue, bg.blue))
        let bottom = luminance(bg.red, bg.green, bg.blue)
        return (max(top, bottom) + 0.05) / (min(top, bottom) + 0.05)
    }

    private static func luminance(_ r: Float, _ g: Float, _ b: Float) -> Double {
        func linear(_ c: Float) -> Double {
            let c = Double(min(max(c, 0), 1))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}

/// Full-bleed page fill. Call sites share this so lists and sheets stay
/// on the same colour.
struct ThemeFill: View {
    var color: Color

    var body: some View {
        color.ignoresSafeArea()
    }
}

extension View {
    /// Full-bleed tinted backdrop behind a List/ScrollView.
    func appBackground(_ color: Color) -> some View {
        self
            .scrollContentBackground(.hidden)
            .background { ThemeFill(color: color) }
    }

    /// Light text on the dark bases, dark on the papers. Midnight and forest
    /// also paint primary type in the warm cream ink.
    func appColorScheme() -> some View {
        modifier(AppColorSchemeModifier())
    }

    /// White glass pill, dark-enough label — the papers get dark type.
    /// Disabled, the pill drops to a wash of the page and the label goes
    /// to dimmed ink: the system's own greying kept the page-coloured
    /// label, which vanished into the grey pill on every dark theme.
    func prominentGlass() -> some View {
        modifier(ProminentGlassModifier())
    }

    /// Solid destructive pill. Plain `.glass` on a delete action renders
    /// the label in the placeholder grey, which reads as a dead control.
    func destructiveGlass() -> some View {
        modifier(DestructiveGlassModifier())
    }
}

private struct ProminentGlassModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .tint(isEnabled ? AppBackground.prominent : AppBackground.wash(0.10))
            .foregroundStyle(isEnabled ? AppBackground.onProminent : AppBackground.ink.opacity(0.5))
    }
}

private struct DestructiveGlassModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.glassProminent)
            .tint(isEnabled ? AppBackground.destructive : AppBackground.wash(0.10))
            .foregroundStyle(isEnabled ? Color.white : AppBackground.ink.opacity(0.5))
    }
}

/// Observes the theme so flipping paper ↔ dark actually updates the
/// window. Does not also push `environment(\.colorScheme)` — that loops
/// with `preferredColorScheme` and crashes AttributeGraph.
private struct AppColorSchemeModifier: ViewModifier {
    @State private var themes = ThemeStore.shared

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(themes.scheme.colorScheme)
            .foregroundStyle(themes.current.ink)
    }
}
