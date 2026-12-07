import MapKit

extension MKMapItem {
    /// The address in parts. iOS 26 deprecated `placemark` for
    /// `addressRepresentations`, which gives the city and region but no
    /// borough, county or postcode: the parts that tell Hackney (London)
    /// from Watford (Hertfordshire), and a street from a whole town. Until
    /// it does, the old placemark is read here, by name, and only here.
    var parts: CLPlacemark? { value(forKey: "placemark") as? CLPlacemark }
}
