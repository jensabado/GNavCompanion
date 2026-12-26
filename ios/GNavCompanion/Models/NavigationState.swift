import CoreLocation
import Foundation

struct RoutePoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
}

struct RouteStop: Codable, Equatable, Identifiable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    let title: String

    init(
        id: UUID = UUID(),
        latitude: Double,
        longitude: Double,
        title: String = "Destination"
    ) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.title = title.isEmpty ? "Destination" : title
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum VehicleMode: String, Codable, CaseIterable, Hashable, Identifiable {
    case twoWheeler = "two_wheeler"
    case driving = "driving"
    case cycling = "cycling"
    case walking = "walking"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twoWheeler: return "Motorbike"
        case .driving: return "Car"
        case .cycling: return "Bicycle"
        case .walking: return "Walk"
        }
    }

    var icon: String {
        switch self {
        case .twoWheeler: return "motorcycle"
        case .driving: return "car.fill"
        case .cycling: return "bicycle"
        case .walking: return "figure.walk"
        }
    }
}

struct NavigationState: Codable, Equatable {
    var version: Int = 2
    var sessionId: String = ""
    var updatedAt: TimeInterval = 0
    var status: String = "idle"
    var vehicleMode: String = VehicleMode.twoWheeler.rawValue
    var stopCount: Int = 0
    var maneuver: String = "straight"
    var maneuverLabel: String = "Ready"
    var roadName: String = ""
    var distanceToStepMeters: Double = 0
    var distanceToDestinationMeters: Double = 0
    var timeToDestinationSeconds: Double = 0
    var etaEpoch: TimeInterval = 0
    var latitude: Double = 0
    var longitude: Double = 0
    var course: Double = 0
    var routePoints: [RoutePoint] = []

    static let idle = NavigationState()

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
