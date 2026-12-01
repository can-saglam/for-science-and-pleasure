import MapKit
import Observation

/// Live city suggestions for the home city field, as Weather and Maps
/// offer them: Apple's completer, kept to towns and cities (no streets,
/// no places), nudged towards where the phone is. One per field.
@Observable
@MainActor
final class CityCompleter: NSObject, MKLocalSearchCompleterDelegate {
    enum Phase: Equatable {
        /// Nothing typed, or a city already chosen.
        case idle
        /// Waiting on the first answer for what's typed.
        case searching
        /// Suggestions are up (possibly for a slightly older query while
        /// the newest one is in flight, so the list doesn't blink).
        case results
        /// The completer answered and nothing matched this query.
        case empty(String)
        /// No network, or MapKit refused.
        case failed
    }

    struct Suggestion: Identifiable, Equatable {
        let id: String
        let completion: MKLocalSearchCompletion
        var title: String { completion.title }
        var subtitle: String { completion.subtitle }

        /// The title with the letters typed so far in bold, from the
        /// completer's own match ranges.
        var highlightedTitle: AttributedString {
            let title = completion.title
            var out = AttributedString()
            var cursor = title.startIndex
            let ranges = completion.titleHighlightRanges
                .compactMap { Range($0.rangeValue, in: title) }
                .sorted { $0.lowerBound < $1.lowerBound }
            for range in ranges where range.lowerBound >= cursor {
                out += AttributedString(title[cursor..<range.lowerBound])
                var bold = AttributedString(title[range])
                bold.inlinePresentationIntent = .stronglyEmphasized
                out += bold
                cursor = range.upperBound
            }
            out += AttributedString(title[cursor...])
            return out
        }
    }

    /// A resolved pick. `ward` names the district typed when the home
    /// became its whole city (Hackney, so London).
    struct Pick: Equatable {
        let home: HomeStore.Home
        let ward: String?
    }

    private(set) var suggestions: [Suggestion] = []
    private(set) var phase: Phase = .idle

    private let completer = MKLocalSearchCompleter()
    private var debounce: Task<Void, Never>?
    private var query = ""

    /// Where to lean the suggestions when there's no fix: the phone's own
    /// country, looked up once per launch.
    private static var countryRegion: MKCoordinateRegion?

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
        // Towns, cities and regions (city-states and the like). Streets,
        // postcodes and points of interest never come back.
        completer.addressFilter = MKAddressFilter(including: [.locality, .administrativeArea])
    }

    /// Called on every keystroke. The completer is asked ~200 ms after
    /// typing pauses, so a fast typist isn't searching every letter.
    func update(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        debounce?.cancel()
        guard !trimmed.isEmpty else {
            clear()
            return
        }
        guard trimmed != query || phase == .failed else { return }
        query = trimmed
        // Rows that still fit what's typed stay while the next answer is
        // fetched; ones that don't go now, so "hack" never sits over a
        // list of Manchesters.
        suggestions = suggestions.filter { $0.title.localizedStandardContains(trimmed) }
        if suggestions.isEmpty, phase == .results { phase = .searching }
        // A "no city" row stays up until the next answer lands.
        if suggestions.isEmpty, !isNoMatch { phase = .searching }
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self else { return }
            await self.lean()
            guard !Task.isCancelled else { return }
            self.completer.queryFragment = trimmed
        }
    }

    /// Asks again for what's typed, after a failure.
    func retry() {
        let again = query
        query = ""
        phase = .searching
        update(again)
    }

    func clear() {
        debounce?.cancel()
        completer.cancel()
        query = ""
        suggestions = []
        phase = .idle
    }

    var isNoMatch: Bool {
        if case .empty = phase { return true }
        return false
    }

    /// True between a keystroke and the completer's answer to it.
    var isWaiting: Bool { query != completer.queryFragment || completer.isSearching }

    /// The map item behind a suggestion, as a home. Names come back in
    /// the phone's language; a lookup in English follows when that
    /// isn't English, so one city stays one name (see `namesLocale`).
    func resolve(_ suggestion: Suggestion) async throws -> Pick? {
        let request = MKLocalSearch.Request(completion: suggestion.completion)
        request.resultTypes = .address
        let items = try await MKLocalSearch(request: request).start().mapItems
        for item in items {
            guard var found = HomeStore.from(item) else { continue }
            // In the phone's language, as the suggestion was.
            let localName = found.locality
            if Locale.current.language.languageCode != .english,
               let english = await Self.english(for: item), let named = HomeStore.from(english) {
                found = HomeStore.Home(
                    locality: named.locality, country: named.country, timezone: found.timezone,
                    lat: found.lat, lng: found.lng, partOf: named.partOf
                )
            }
            if let city = HomeStore.widerCity(for: found) {
                return Pick(home: city, ward: found.locality)
            }
            // MapKit often answers a district with its city outright
            // (Hackney comes back as London), so the name tapped is the
            // ward when it isn't the city's.
            let tapped = suggestion.title.split(separator: ",").first.map {
                $0.trimmingCharacters(in: .whitespaces)
            } ?? ""
            let same = tapped.compare(localName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            return Pick(home: found, ward: tapped.isEmpty || same ? nil : tapped)
        }
        return nil
    }

    private static func english(for item: MKMapItem) async -> MKMapItem? {
        guard let request = MKReverseGeocodingRequest(location: item.location) else { return nil }
        request.preferredLocale = HomeStore.namesLocale
        return try? await request.mapItems.first
    }

    /// Near the phone when there's a fix; otherwise its country.
    private func lean() async {
        if let here = LocationStore.shared.location {
            completer.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 400_000, longitudinalMeters: 400_000)
            return
        }
        if let region = Self.countryRegion {
            completer.region = region
            return
        }
        guard let code = Locale.current.region?.identifier,
              let country = Locale.current.localizedString(forRegionCode: code)
        else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = country
        request.resultTypes = .address
        guard let region = try? await MKLocalSearch(request: request).start().boundingRegion else { return }
        Self.countryRegion = region
        completer.region = region
    }

    // MARK: MKLocalSearchCompleterDelegate

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { take(completer.results, for: completer.queryFragment) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        let notFound = (error as? MKError)?.code == .placemarkNotFound
        MainActor.assumeIsolated {
            guard !query.isEmpty else { return }
            if notFound {
                take([], for: completer.queryFragment)
            } else {
                suggestions = []
                phase = .failed
            }
        }
    }

    private func take(_ results: [MKLocalSearchCompletion], for fragment: String) {
        guard !query.isEmpty, fragment == query else { return }
        var seen = Set<String>()
        var next: [Suggestion] = []
        for result in results {
            let id = "\(result.title)|\(result.subtitle)"
            guard seen.insert(id).inserted else { continue }
            next.append(Suggestion(id: id, completion: result))
            if next.count == 5 { break }
        }
        suggestions = next
        phase = next.isEmpty ? .empty(fragment) : .results
    }
}
