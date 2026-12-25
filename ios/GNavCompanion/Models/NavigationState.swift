import CoreLocation
import Foundation

struct RoutePoint: Codable, Equatable {
    let latitude: Double
    let longitude: Double
}

struct NavigationState: Codable, Equatable {
    var version: Int = 1
    var sessionId: String = ""
    var updatedAt: TimeInterval = 0
    var status: String = "idle"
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
