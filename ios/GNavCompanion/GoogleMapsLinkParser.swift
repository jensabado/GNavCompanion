import CoreLocation
import Foundation

struct DestinationImport {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let avoidTolls: Bool?
    let avoidHighways: Bool?
}

enum GoogleMapsLinkParser {
    static func parse(_ rawValue: String) -> DestinationImport? {
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        let decoded = raw.removingPercentEncoding ?? raw
        var title: String?
        var avoidTolls: Bool?
        var avoidHighways: Bool?
        var preferredCoordinate: CLLocationCoordinate2D?

        if let url = URL(string: raw), let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let items = components.queryItems ?? []
            let values = Dictionary(items.map { ($0.name.lowercased(), $0.value ?? "") }, uniquingKeysWith: { first, _ in first })

            for key in ["destination", "daddr", "q"] {
                guard let value = values[key], !value.isEmpty else { continue }
                if let coordinate = coordinate(in: value) {
                    preferredCoordinate = coordinate
                    break
                }
                title = value
            }

            if let rawAvoid = values["avoid"], !rawAvoid.isEmpty {
                let avoid = rawAvoid.lowercased()
                // Google Maps links may spell these out (avoid=tolls,highways)
                // or use compact flags in the same value (avoid=t,h).
                avoidTolls = avoid.contains("toll") || avoid.contains("t")
                avoidHighways = avoid.contains("highway") || avoid.contains("h")
            }
            if let rawDirectionFlags = values["dirflg"], !rawDirectionFlags.isEmpty {
                // A normal driving flag such as dirflg=d must not turn off
                // the app's default avoidance settings. Only explicit t/h
                // flags override the corresponding preference.
                let directionFlags = rawDirectionFlags.lowercased()
                if directionFlags.contains("t") { avoidTolls = true }
                if directionFlags.contains("h") { avoidHighways = true }
            }
        }

        let coordinate = preferredCoordinate ?? coordinate(in: decoded)
        guard let coordinate else { return nil }
        return DestinationImport(
            coordinate: coordinate,
            title: title,
            avoidTolls: avoidTolls,
            avoidHighways: avoidHighways
        )
    }

    private static func coordinate(in value: String) -> CLLocationCoordinate2D? {
        let pattern = #"(-?\d{1,3}(?:\.\d+)?)[,\s]+(-?\d{1,3}(?:\.\d+)?)"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        let matches = expression.matches(in: value, range: range)

        for match in matches.reversed() {
            guard match.numberOfRanges == 3,
                  let latitudeRange = Range(match.range(at: 1), in: value),
                  let longitudeRange = Range(match.range(at: 2), in: value),
                  let latitude = Double(value[latitudeRange]),
                  let longitude = Double(value[longitudeRange]),
                  (-90.0...90.0).contains(latitude),
                  (-180.0...180.0).contains(longitude)
            else { continue }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        return nil
    }
}
