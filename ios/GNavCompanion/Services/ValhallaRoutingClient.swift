import CoreLocation
import Foundation

struct ValhallaManeuver: Decodable {
    let type: Int
    let instruction: String
    let streetNames: [String]
    let timeSeconds: Double
    let lengthKilometers: Double
    let beginShapeIndex: Int
    let endShapeIndex: Int
    let hasToll: Bool
    let hasHighway: Bool

    private enum CodingKeys: String, CodingKey {
        case type
        case instruction
        case streetNames = "street_names"
        case timeSeconds = "time"
        case lengthKilometers = "length"
        case beginShapeIndex = "begin_shape_index"
        case endShapeIndex = "end_shape_index"
        case hasToll = "toll"
        case hasHighway = "highway"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        instruction = try container.decodeIfPresent(String.self, forKey: .instruction) ?? "Continue"
        streetNames = try container.decodeIfPresent([String].self, forKey: .streetNames) ?? []
        timeSeconds = try container.decodeIfPresent(Double.self, forKey: .timeSeconds) ?? 0
        lengthKilometers = try container.decodeIfPresent(Double.self, forKey: .lengthKilometers) ?? 0
        beginShapeIndex = try container.decodeIfPresent(Int.self, forKey: .beginShapeIndex) ?? 0
        endShapeIndex = try container.decodeIfPresent(Int.self, forKey: .endShapeIndex) ?? beginShapeIndex
        hasToll = try container.decodeIfPresent(Bool.self, forKey: .hasToll) ?? false
        hasHighway = try container.decodeIfPresent(Bool.self, forKey: .hasHighway) ?? false
    }
}

struct ValhallaRoute {
    let points: [CLLocationCoordinate2D]
    let maneuvers: [ValhallaManeuver]
    let lengthMeters: Double
    let timeSeconds: Double
    let hasToll: Bool
    let hasHighway: Bool
}

private struct ValhallaLocation: Encodable {
    let lat: Double
    let lon: Double
    let type: String
}

private struct ValhallaMotorcycleOptions: Encodable {
    let useTolls: Double
    let useHighways: Double
    let excludeTolls: Bool
    let excludeHighways: Bool

    private enum CodingKeys: String, CodingKey {
        case useTolls = "use_tolls"
        case useHighways = "use_highways"
        case excludeTolls = "exclude_tolls"
        case excludeHighways = "exclude_highways"
    }
}

private struct ValhallaCostingOptions: Encodable {
    let motorcycle: ValhallaMotorcycleOptions
}

private struct ValhallaDirectionsOptions: Encodable {
    let units = "kilometers"
    let narrative = true
}

private struct ValhallaRouteRequest: Encodable {
    let locations: [ValhallaLocation]
    let costing = "motorcycle"
    let costingOptions: ValhallaCostingOptions
    let units = "kilometers"
    let language = "en-US"
    let directionsOptions = ValhallaDirectionsOptions()

    private enum CodingKeys: String, CodingKey {
        case locations
        case costing
        case costingOptions = "costing_options"
        case units
        case language
        case directionsOptions = "directions_options"
    }
}

private struct ValhallaTripSummary: Decodable {
    let timeSeconds: Double
    let lengthKilometers: Double
    let hasToll: Bool
    let hasHighway: Bool

    private enum CodingKeys: String, CodingKey {
        case timeSeconds = "time"
        case lengthKilometers = "length"
        case hasToll = "has_toll"
        case hasHighway = "has_highway"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timeSeconds = try container.decodeIfPresent(Double.self, forKey: .timeSeconds) ?? 0
        lengthKilometers = try container.decodeIfPresent(Double.self, forKey: .lengthKilometers) ?? 0
        hasToll = try container.decodeIfPresent(Bool.self, forKey: .hasToll) ?? false
        hasHighway = try container.decodeIfPresent(Bool.self, forKey: .hasHighway) ?? false
    }
}

private struct ValhallaTripLeg: Decodable {
    let shape: String
    let summary: ValhallaTripSummary
    let maneuvers: [ValhallaManeuver]
}

private struct ValhallaTrip: Decodable {
    let summary: ValhallaTripSummary
    let legs: [ValhallaTripLeg]
}

private struct ValhallaResponse: Decodable {
    let trip: ValhallaTrip?
    let statusMessage: String?

    private enum CodingKeys: String, CodingKey {
        case trip
        case statusMessage = "status_message"
    }
}

enum ValhallaRoutingError: LocalizedError {
    case invalidURL
    case emptyRoute
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid Valhalla route server URL."
        case .emptyRoute:
            return "Valhalla returned an empty route."
        case .server(let message):
            return message
        }
    }
}

final class ValhallaRoutingClient {
    private let routeURL: URL
    private let clientID: String
    private let session: URLSession

    init(routeURLString: String, clientID: String) {
        routeURL = URL(string: routeURLString) ?? URL(string: "https://valhalla1.openstreetmap.de/route")!
        self.clientID = clientID
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 35
        session = URLSession(configuration: configuration)
    }

    @discardableResult
    func calculateRoute(
        from start: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        avoidTolls: Bool,
        avoidHighways: Bool,
        completion: @escaping (Result<ValhallaRoute, Error>) -> Void
    ) -> URLSessionDataTask? {
        let options = ValhallaMotorcycleOptions(
            useTolls: avoidTolls ? 0.0 : 0.5,
            useHighways: avoidHighways ? 0.0 : 0.5,
            excludeTolls: avoidTolls,
            excludeHighways: avoidHighways
        )
        let requestBody = ValhallaRouteRequest(
            locations: [
                ValhallaLocation(lat: start.latitude, lon: start.longitude, type: "break"),
                ValhallaLocation(lat: destination.latitude, lon: destination.longitude, type: "break"),
            ],
            costingOptions: ValhallaCostingOptions(motorcycle: options)
        )

        var request = URLRequest(url: routeURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(clientID, forHTTPHeaderField: "X-Client-Id")
        guard let body = try? JSONEncoder().encode(requestBody) else {
            completion(.failure(ValhallaRoutingError.server("Could not encode route request.")))
            return nil
        }
        request.httpBody = body

        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let httpResponse = response as? HTTPURLResponse, let data else {
                DispatchQueue.main.async {
                    completion(.failure(ValhallaRoutingError.server("No response from route server.")))
                }
                return
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                let message = String(data: data, encoding: .utf8) ?? "Route server returned HTTP \(httpResponse.statusCode)."
                DispatchQueue.main.async { completion(.failure(ValhallaRoutingError.server(message))) }
                return
            }
            do {
                let response = try JSONDecoder().decode(ValhallaResponse.self, from: data)
                guard let trip = response.trip, let firstLeg = trip.legs.first else {
                    throw ValhallaRoutingError.server(response.statusMessage ?? "Route server returned no trip.")
                }
                let points = Self.decodePolyline6(firstLeg.shape)
                guard points.count > 1 else { throw ValhallaRoutingError.emptyRoute }
                let route = ValhallaRoute(
                    points: points,
                    maneuvers: firstLeg.maneuvers,
                    lengthMeters: trip.summary.lengthKilometers * 1000,
                    timeSeconds: trip.summary.timeSeconds,
                    hasToll: trip.summary.hasToll,
                    hasHighway: trip.summary.hasHighway
                )
                DispatchQueue.main.async { completion(.success(route)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
        task.resume()
        return task
    }

    private static func decodePolyline6(_ encoded: String) -> [CLLocationCoordinate2D] {
        let bytes = Array(encoded.utf8)
        var index = 0
        var latitude = 0
        var longitude = 0
        var points: [CLLocationCoordinate2D] = []

        while index < bytes.count {
            guard let latitudeDelta = decodeComponent(bytes, index: &index),
                  let longitudeDelta = decodeComponent(bytes, index: &index) else { break }
            latitude += latitudeDelta
            longitude += longitudeDelta
            points.append(CLLocationCoordinate2D(
                latitude: Double(latitude) / 1_000_000,
                longitude: Double(longitude) / 1_000_000
            ))
        }
        return points
    }

    private static func decodeComponent(_ bytes: [UInt8], index: inout Int) -> Int? {
        var result = 0
        var shift = 0
        while index < bytes.count {
            let byte = Int(bytes[index]) - 63
            index += 1
            result |= (byte & 0x1f) << shift
            shift += 5
            if byte < 0x20 {
                return (result & 1) == 1 ? ~(result >> 1) : result >> 1
            }
        }
        return nil
    }
}
