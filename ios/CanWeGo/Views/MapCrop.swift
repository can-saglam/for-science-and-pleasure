import MapKit
import SwiftUI

/// The streets round a place, as a still: what a rotation tile shows when
/// the place has no photo. Muted, flat and a little soft, so once the tile
/// tones it, it reads as the lie of the land rather than a map to use. The
/// spot sits a third of the way down, above where the name melts in.
struct MapCrop: View {
    let lat: Double
    let lng: Double
    let size: CGSize
    /// Drawn light or dark to suit the theme, so the toning has contrast
    /// to work with.
    let dark: Bool
    /// The dot on the spot.
    let pin: Color

    @Environment(\.displayScale) private var scale
    @State private var shot: MapStill.Shot?

    init(lat: Double, lng: Double, size: CGSize, dark: Bool, pin: Color) {
        self.lat = lat
        self.lng = lng
        self.size = size
        self.dark = dark
        self.pin = pin
        // Already drawn: there from the first frame, so a tile drawn afresh
        // for the same place (the shelf taking over from the row it was
        // kept in) doesn't fade its map in all over again.
        _shot = State(initialValue: MapStill.cached(Self.request(lat: lat, lng: lng, size: size, dark: dark)))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let shot {
                // MapKit can't leave street names out of a still, so a
                // little softness keeps them from being read.
                Image(uiImage: shot.image)
                    .resizable()
                    .blur(radius: 1.6, opaque: true)
                    .transition(.opacity)
                Circle()
                    .fill(pin)
                    .frame(width: 9, height: 9)
                    .position(shot.spot)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.easeOut(duration: 0.25), value: shot?.image)
        .task(id: request) {
            let next = await MapStill.shot(request, scale: scale)
            if !Task.isCancelled { shot = next }
        }
        .accessibilityHidden(true)
    }

    // About four streets across; the centre dropped so the spot sits high
    // in the tile.
    private var request: MapStill.Request {
        Self.request(lat: lat, lng: lng, size: size, dark: dark)
    }

    /// Drawn ahead, so a tile made for this place has its map from the
    /// first frame.
    @MainActor
    static func warm(lat: Double, lng: Double, size: CGSize, dark: Bool, scale: CGFloat) {
        let request = request(lat: lat, lng: lng, size: size, dark: dark)
        guard MapStill.cached(request) == nil else { return }
        Task { _ = await MapStill.shot(request, scale: scale) }
    }

    private static func request(lat: Double, lng: Double, size: CGSize, dark: Bool) -> MapStill.Request {
        MapStill.Request(lat: lat, lng: lng, size: size, across: 0.006, raise: 0.17, dark: dark)
    }
}

/// The drawer's map, as a still in the theme's colour: the colour is
/// painted into the picture's own pixels, so nothing is blended over a
/// live map on screen (which some phones draw as a blank panel). It
/// leans towards the ink so it stands off the drawer, lighter on a dark
/// theme and darker on a light one. Tapping it opens the maps app, so it
/// never needed to move.
struct ThemedMap: View {
    let lat: Double
    let lng: Double
    let height: CGFloat
    /// Degrees of latitude it shows top to bottom.
    let across: Double
    /// The spot's mark.
    let spot: UIImage
    /// Found a moment ago: the mark comes down from just above once the
    /// map is drawn and lands with a small bounce.
    var drops = false

    @Environment(\.displayScale) private var scale
    @State private var width: CGFloat = 0
    @State private var shot: MapStill.Shot?
    @State private var landed = false

    /// How far the map leans towards the ink. A light theme's map starts
    /// out nearly white, so it has further to go.
    @MainActor static var lift: Double { AppBackground.theme.isLight ? 0.38 : 0.12 }

    var body: some View {
        Rectangle()
            // What it settles to, while the picture is drawn.
            .fill(AppBackground.base.mix(with: AppBackground.ink, by: Self.lift))
            .overlay(alignment: .topLeading) {
                if let shot {
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: shot.image)
                            .resizable()
                        Image(uiImage: spot)
                            .opacity(landed || !drops ? 1 : 0)
                            .animation(.easeOut(duration: 0.15), value: landed)
                            .offset(y: landed || !drops ? 0 : -34)
                            .animation(.spring(duration: 0.6, bounce: 0.5), value: landed)
                            .position(shot.spot)
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { width = $0 }
            .animation(.easeOut(duration: 0.25), value: shot?.image)
            .task(id: request) {
                guard let request else { return }
                // A drawer measures narrow while it opens; a still for that
                // width can land after the full one, so it gives way.
                let next = await MapStill.shot(request, scale: scale)
                if !Task.isCancelled { shot = next }
            }
            .task(id: shot != nil) {
                guard drops, shot != nil, !landed else { return }
                // A beat for the map to fade in before the mark comes down.
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { landed = true }
            }
    }

    private var request: MapStill.Request? {
        guard width > 0 else { return nil }
        let ink = UIColor(AppBackground.ink).withAlphaComponent(Self.lift)
        return MapStill.Request(
            lat: lat, lng: lng, size: CGSize(width: width, height: height), across: across, raise: 0,
            dark: !AppBackground.theme.isLight,
            tint: UIColor(AppBackground.base), wash: ink
        )
    }
}

/// Map stills, made once per place, size and look and kept while the app
/// runs.
enum MapStill {
    struct Shot {
        let image: UIImage
        let spot: CGPoint
    }

    struct Request: Hashable {
        let lat: Double
        let lng: Double
        let size: CGSize
        /// Degrees of latitude top to bottom.
        let across: Double
        /// How far above the middle the spot sits, as a share of the height.
        let raise: Double
        let dark: Bool
        /// Painted over in this colour's hue, keeping the map's own light
        /// and shade.
        var tint: UIColor?
        /// Then laid over the whole picture.
        var wash: UIColor?

        var key: NSString {
            let colours = [tint, wash].map { $0.map(Self.hex) ?? "-" }.joined(separator: ",")
            return String(
                format: "%.5f,%.5f,%.0fx%.0f,%.4f,%.2f,%d,%@",
                lat, lng, size.width, size.height, across, raise, dark ? 1 : 0, colours
            ) as NSString
        }

        private static func hex(_ c: UIColor) -> String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "%02x%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255), Int(a * 255))
        }
    }

    private static let cache = NSCache<NSString, Box>()
    private final class Box {
        let shot: Shot
        init(_ shot: Shot) { self.shot = shot }
    }

    /// The still if it's been drawn already, without waiting.
    @MainActor
    static func cached(_ request: Request) -> Shot? {
        cache.object(forKey: request.key)?.shot
    }

    @MainActor
    static func shot(_ request: Request, scale: CGFloat) async -> Shot? {
        let key = request.key
        if let hit = cache.object(forKey: key) { return hit.shot }
        let size = request.size
        guard size.width > 0, size.height > 0 else { return nil }

        let span = MKCoordinateSpan(
            latitudeDelta: request.across,
            longitudeDelta: request.across * size.width / size.height
        )
        let spot = CLLocationCoordinate2D(latitude: request.lat, longitude: request.lng)
        let centre = CLLocationCoordinate2D(
            latitude: request.lat - span.latitudeDelta * request.raise,
            longitude: request.lng
        )

        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: centre, span: span)
        options.size = size
        options.scale = scale
        options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = false
        options.traitCollection = UITraitCollection(userInterfaceStyle: request.dark ? .dark : .light)

        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        var image = snapshot.image
        if request.tint != nil || request.wash != nil {
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            format.opaque = true
            let raw = image
            image = UIGraphicsImageRenderer(size: raw.size, format: format).image { context in
                // The CoreGraphics fill: the renderer's own fill paints over
                // in copy mode, whatever blend is set.
                let cg = context.cgContext
                let bounds = CGRect(origin: .zero, size: raw.size)
                raw.draw(in: bounds)
                if let tint = request.tint {
                    cg.setBlendMode(.color)
                    cg.setFillColor(tint.cgColor)
                    cg.fill(bounds)
                }
                if let wash = request.wash {
                    cg.setBlendMode(.normal)
                    cg.setFillColor(wash.cgColor)
                    cg.fill(bounds)
                }
            }
        }
        let shot = Shot(image: image, spot: snapshot.point(for: spot))
        cache.setObject(Box(shot), forKey: key)
        return shot
    }
}
