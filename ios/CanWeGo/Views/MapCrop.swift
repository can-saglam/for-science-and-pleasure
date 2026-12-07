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
    @State private var shot: MapCrop.Shot?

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
        .task(id: key) { shot = await Self.shot(lat: lat, lng: lng, size: size, dark: dark, scale: scale) }
        .accessibilityHidden(true)
    }

    private var key: String { Self.key(lat: lat, lng: lng, size: size, dark: dark) }

    struct Shot {
        let image: UIImage
        let spot: CGPoint
    }

    private static let cache = NSCache<NSString, Box>()
    private final class Box {
        let shot: Shot
        init(_ shot: Shot) { self.shot = shot }
    }

    private static func key(lat: Double, lng: Double, size: CGSize, dark: Bool) -> String {
        String(format: "%.5f,%.5f,%.0fx%.0f,%d", lat, lng, size.width, size.height, dark ? 1 : 0)
    }

    @MainActor
    private static func shot(lat: Double, lng: Double, size: CGSize, dark: Bool, scale: CGFloat) async -> Shot? {
        let key = key(lat: lat, lng: lng, size: size, dark: dark) as NSString
        if let hit = cache.object(forKey: key) { return hit.shot }
        guard size.width > 0, size.height > 0 else { return nil }

        // About four streets across; the centre dropped so the spot sits
        // high in the tile.
        let span = MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006 * size.width / size.height)
        let spot = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        let centre = CLLocationCoordinate2D(latitude: lat - span.latitudeDelta * 0.17, longitude: lng)

        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: centre, span: span)
        options.size = size
        options.scale = scale
        options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = false
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)

        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let shot = Shot(image: snapshot.image, spot: snapshot.point(for: spot))
        cache.setObject(Box(shot), forKey: key)
        return shot
    }
}
