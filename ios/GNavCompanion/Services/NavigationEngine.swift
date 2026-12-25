import Combine
import CoreLocation
import Foundation
import MapLibre
import UIKit

final class NavigationEngine: NSObject, ObservableObject {
    @Published private(set) var state = NavigationState.idle
    @Published private(set) var isNavigationReady = false
    @Published private(set) var isNavigating = false
    @Published private(set) var routeServerMessage = ""
    @Published var avoidTolls = true
    @Published var avoidHighways = true

    let mapView: MLNMapView

    private let bridge = LocalBridgeServer()
    private let remoteRelay = RemoteRelayClient()
    private let locationManager = CLLocationManager()
    private let routeClient: ValhallaRoutingClient
    private var sessionId = UUID().uuidString
    private var currentLocation: CLLocation?
    private var destination: CLLocationCoordinate2D?
    private var destinationTitle = "Destination"
    private var route: ValhallaRoute?
    private var routeTask: URLSessionDataTask?
    private var lastRerouteAt = Date.distantPast
    private var mapStyleLoaded = false

    override init() {
        let initialCoordinate = CLLocationCoordinate2D(latitude: 14.8442378, longitude: 120.4736508)
        let mapStyleURL = URL(string: (Bundle.main.object(forInfoDictionaryKey: "MapStyleURL") as? String)
            ?? "https://tiles.openfreemap.org/styles/bright")
        mapView = MLNMapView(frame: .zero, styleURL: mapStyleURL)

        let routeURL = (Bundle.main.object(forInfoDictionaryKey: "ValhallaRouteURL") as? String)
            ?? "https://valhalla1.openstreetmap.de/route"
        let clientID = (Bundle.main.object(forInfoDictionaryKey: "ValhallaClientID") as? String)
            ?? "gnav-companion"
        routeClient = ValhallaRoutingClient(routeURLString: routeURL, clientID: clientID)

        super.init()

        mapView.delegate = self
        mapView.setCenter(initialCoordinate, zoomLevel: 14, animated: false)
        mapView.logoViewMargins = CGPoint(x: 12, y: 12)
        mapView.compassViewMargins = CGPoint(x: 12, y: 12)
        mapView.showsScale = true
        mapView.scaleBarUsesMetricSystem = true
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = false

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 5
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false

        bridge.start()
        bridge.update(state: state)
        updateAuthorizationState()
    }

    deinit {
        routeTask?.cancel()
        locationManager.stopUpdatingLocation()
        bridge.stop()
        remoteRelay?.stop()
    }

    func prepare() {
        updateAuthorizationState()
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestAlwaysAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            isNavigationReady = true
        default:
            isNavigationReady = false
            routeServerMessage = "Location access is required for navigation."
        }
    }

    func startNavigation(latitude: Double, longitude: Double, title: String) {
        guard isNavigationReady else {
            routeServerMessage = "Allow Location Access first, then start navigation."
            prepare()
            return
        }
        guard (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else {
            routeServerMessage = "Invalid destination coordinates."
            return
        }

        routeTask?.cancel()
        routeTask = nil
        route = nil
        destination = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        destinationTitle = title.isEmpty ? "Destination" : title
        sessionId = UUID().uuidString
        isNavigating = true
        routeServerMessage = "Open-source routing · Valhalla + OpenStreetMap"
        UIApplication.shared.isIdleTimerDisabled = true
        remoteRelay?.start()
        locationManager.startUpdatingLocation()
        publish(
            status: "locating",
            maneuver: "straight",
            maneuverLabel: "LOCATING GPS",
            roadName: "Waiting for iPhone GPS",
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: []
        )

        if let currentLocation {
            requestRoute(from: currentLocation.coordinate, status: "locating")
        }
    }

    func stopNavigation() {
        routeTask?.cancel()
        routeTask = nil
        locationManager.stopUpdatingLocation()
        isNavigating = false
        destination = nil
        route = nil
        UIApplication.shared.isIdleTimerDisabled = false
        refreshMapOverlay()
        publish(status: "idle", maneuverLabel: "READY", roadName: "", routePoints: [])
        remoteRelay?.stop()
    }

    private func updateAuthorizationState() {
        let status = locationManager.authorizationStatus
        isNavigationReady = status == .authorizedAlways || status == .authorizedWhenInUse
    }

    private func requestRoute(from coordinate: CLLocationCoordinate2D, status: String) {
        guard isNavigating, let destination, routeTask == nil else { return }
        lastRerouteAt = Date()
        publish(
            status: status,
            maneuver: "straight",
            maneuverLabel: status == "rerouting" ? "REROUTING" : "CALCULATING ROUTE",
            roadName: "Valhalla · OpenStreetMap",
            coordinate: coordinate,
            course: currentLocation?.course,
            routePoints: routePointsForWatch()
        )

        routeTask = routeClient.calculateRoute(
            from: coordinate,
            to: destination,
            avoidTolls: avoidTolls,
            avoidHighways: avoidHighways
        ) { [weak self] result in
            guard let self else { return }
            self.routeTask = nil
            switch result {
            case .success(let newRoute):
                self.route = newRoute
                self.routeServerMessage = self.routeWarning(for: newRoute)
                self.refreshMapOverlay()
                if let location = self.currentLocation {
                    self.updateProgress(at: location)
                }
            case .failure(let error):
                self.routeServerMessage = self.friendlyError(error)
                if self.route == nil {
                    self.isNavigating = false
                    self.locationManager.stopUpdatingLocation()
                    UIApplication.shared.isIdleTimerDisabled = false
                    self.publish(status: "error", maneuverLabel: "ROUTE ERROR", roadName: self.routeServerMessage)
                } else {
                    self.publish(status: "rerouting", maneuverLabel: "REROUTING", roadName: self.routeServerMessage)
                }
            }
        }
    }

    private func updateProgress(at location: CLLocation) {
        guard isNavigating, let route, !route.points.isEmpty else { return }
        currentLocation = location
        updateUserLocationOnMap(location)

        let nearest = nearestRoutePoint(to: location, in: route.points)
        let destinationDistance = distanceAlong(route.points, from: nearest.index, to: route.points.count - 1)
        if destinationDistance < 35 {
            finishArrival(at: location)
            return
        }

        if nearest.distanceMeters > 75,
           routeTask == nil,
           Date().timeIntervalSince(lastRerouteAt) > 12 {
            requestRoute(from: location.coordinate, status: "rerouting")
            return
        }

        let maneuver = route.maneuvers.first { nearest.index <= $0.endShapeIndex }
        let stepEndIndex = min(max(maneuver?.endShapeIndex ?? route.points.count - 1, nearest.index), route.points.count - 1)
        let stepDistance = distanceAlong(route.points, from: nearest.index, to: stepEndIndex)
        let progressRatio = route.lengthMeters > 0 ? min(1, max(0, destinationDistance / route.lengthMeters)) : 0
        let remainingSeconds = route.timeSeconds * progressRatio
        let maneuverInfo = maneuverDisplay(for: maneuver)
        publish(
            status: "enroute",
            maneuver: maneuverInfo.key,
            maneuverLabel: maneuverInfo.label,
            roadName: maneuver?.streetNames.first ?? "Continue",
            distanceToStepMeters: stepDistance,
            distanceToDestinationMeters: destinationDistance,
            timeToDestinationSeconds: remainingSeconds,
            coordinate: location.coordinate,
            course: location.course >= 0 ? location.course : nil,
            routePoints: routePointsForWatch()
        )
        updateMapCamera(location)
    }

    private func finishArrival(at location: CLLocation) {
        isNavigating = false
        locationManager.stopUpdatingLocation()
        UIApplication.shared.isIdleTimerDisabled = false
        publish(
            status: "arrived",
            maneuver: "destination",
            maneuverLabel: "ARRIVED",
            roadName: destinationTitle,
            coordinate: location.coordinate,
            course: location.course >= 0 ? location.course : nil,
            routePoints: routePointsForWatch()
        )
    }

    private func publish(
        status: String,
        maneuver: String = "straight",
        maneuverLabel: String = "READY",
        roadName: String = "",
        distanceToStepMeters: Double = 0,
        distanceToDestinationMeters: Double = 0,
        timeToDestinationSeconds: Double = 0,
        coordinate: CLLocationCoordinate2D? = nil,
        course: Double? = nil,
        routePoints: [RoutePoint]? = nil
    ) {
        var next = state
        next.sessionId = sessionId
        next.updatedAt = Date().timeIntervalSince1970
        next.status = status
        next.maneuver = maneuver
        next.maneuverLabel = maneuverLabel
        next.roadName = roadName
        next.distanceToStepMeters = distanceToStepMeters
        next.distanceToDestinationMeters = distanceToDestinationMeters
        next.timeToDestinationSeconds = timeToDestinationSeconds
        next.etaEpoch = Date().timeIntervalSince1970 + timeToDestinationSeconds
        if let coordinate {
            next.latitude = coordinate.latitude
            next.longitude = coordinate.longitude
        }
        if let course, course >= 0 { next.course = course }
        if let routePoints { next.routePoints = routePoints }
        state = next
        bridge.update(state: next)
        remoteRelay?.update(state: next)
    }

    private func routePointsForWatch() -> [RoutePoint] {
        guard let points = route?.points, !points.isEmpty else { return [] }
        let stride = max(1, Int(ceil(Double(points.count) / 160.0)))
        var result: [RoutePoint] = []
        for index in Swift.stride(from: 0, to: points.count, by: stride) {
            let point = points[index]
            result.append(RoutePoint(latitude: point.latitude, longitude: point.longitude))
        }
        if let last = points.last,
           result.last?.latitude != last.latitude || result.last?.longitude != last.longitude {
            result.append(RoutePoint(latitude: last.latitude, longitude: last.longitude))
        }
        return result
    }

    private func nearestRoutePoint(to location: CLLocation, in points: [CLLocationCoordinate2D]) -> (index: Int, distanceMeters: Double) {
        var bestIndex = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (index, point) in points.enumerated() {
            let distance = location.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude))
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return (bestIndex, bestDistance)
    }

    private func distanceAlong(_ points: [CLLocationCoordinate2D], from start: Int, to end: Int) -> Double {
        guard !points.isEmpty else { return 0 }
        let lower = min(max(0, start), points.count - 1)
        let upper = min(max(lower, end), points.count - 1)
        guard upper > lower else { return 0 }
        var distance = 0.0
        for index in lower..<upper {
            let a = CLLocation(latitude: points[index].latitude, longitude: points[index].longitude)
            let b = CLLocation(latitude: points[index + 1].latitude, longitude: points[index + 1].longitude)
            distance += a.distance(from: b)
        }
        return distance
    }

    private func maneuverDisplay(for maneuver: ValhallaManeuver?) -> (key: String, label: String) {
        let text = maneuver?.instruction.lowercased() ?? "continue"
        if text.contains("u-turn") || text.contains("uturn") { return ("u-turn", "U-TURN") }
        if text.contains("roundabout") { return ("roundabout", "ROUNDABOUT") }
        if text.contains("left") { return ("left", "TURN LEFT") }
        if text.contains("right") { return ("right", "TURN RIGHT") }
        if text.contains("merge") { return ("merge", "MERGE") }
        return ("straight", "STRAIGHT")
    }

    private func routeWarning(for route: ValhallaRoute) -> String {
        if avoidTolls && route.hasToll { return "Warning: route still contains a toll segment." }
        if avoidHighways && route.hasHighway { return "Warning: route still contains a highway segment." }
        return "Valhalla route · OSM data · no Google API key"
    }

    private func friendlyError(_ error: Error) -> String {
        let message = error.localizedDescription.replacingOccurrences(of: "\n", with: " ")
        return message.count > 180 ? String(message.prefix(180)) + "…" : message
    }

    private func updateMapCamera(_ location: CLLocation) {
        guard mapStyleLoaded else { return }
        let direction = location.course >= 0 ? location.course : mapView.direction
        mapView.setCenter(location.coordinate, zoomLevel: 16, direction: direction, animated: true)
    }

    private func updateUserLocationOnMap(_ location: CLLocation) {
        guard mapStyleLoaded else { return }
        refreshMapOverlay(currentLocation: location.coordinate)
    }

    private func refreshMapOverlay(currentLocation: CLLocationCoordinate2D? = nil) {
        guard let style = mapView.style else { return }
        let routeLayerID = "gnav-route-layer"
        let routeCasingID = "gnav-route-casing"
        let routeSourceID = "gnav-route-source"
        let userLayerID = "gnav-user-layer"
        let userSourceID = "gnav-user-source"

        [routeLayerID, routeCasingID, userLayerID]
            .compactMap { style.layer(withIdentifier: $0) }
            .forEach { style.removeLayer($0) }
        [routeSourceID, userSourceID]
            .compactMap { style.source(withIdentifier: $0) }
            .forEach { style.removeSource($0) }

        if let points = route?.points, points.count > 1 {
            let feature = points.withUnsafeBufferPointer { buffer in
                MLNPolylineFeature(coordinates: buffer.baseAddress!, count: UInt(buffer.count))
            }
            let source = MLNShapeSource(identifier: routeSourceID, shape: feature, options: nil)
            style.addSource(source)

            let casing = MLNLineStyleLayer(identifier: routeCasingID, source: source)
            casing.lineJoin = NSExpression(forConstantValue: "round")
            casing.lineCap = NSExpression(forConstantValue: "round")
            casing.lineColor = NSExpression(forConstantValue: UIColor(white: 0.08, alpha: 0.82))
            casing.lineWidth = NSExpression(forConstantValue: 10)
            style.addLayer(casing)

            let line = MLNLineStyleLayer(identifier: routeLayerID, source: source)
            line.lineJoin = NSExpression(forConstantValue: "round")
            line.lineCap = NSExpression(forConstantValue: "round")
            line.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
            line.lineWidth = NSExpression(forConstantValue: 6)
            style.addLayer(line)
        }

        if let currentLocation {
            let feature = MLNPointFeature()
            feature.coordinate = currentLocation
            let source = MLNShapeSource(identifier: userSourceID, shape: feature, options: nil)
            style.addSource(source)
            let dot = MLNCircleStyleLayer(identifier: userLayerID, source: source)
            dot.circleColor = NSExpression(forConstantValue: UIColor.systemBlue)
            dot.circleRadius = NSExpression(forConstantValue: 8)
            dot.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            dot.circleStrokeWidth = NSExpression(forConstantValue: 3)
            style.addLayer(dot)
        }
    }
}

extension NavigationEngine: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        mapStyleLoaded = true
        refreshMapOverlay(currentLocation: currentLocation?.coordinate)
    }
}

extension NavigationEngine: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        updateAuthorizationState()
        if isNavigationReady, isNavigating {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        routeServerMessage = "GPS error: \(error.localizedDescription)"
        if isNavigating, route == nil {
            publish(status: "error", maneuverLabel: "GPS ERROR", roadName: routeServerMessage)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        currentLocation = location
        updateUserLocationOnMap(location)
        guard isNavigating else { return }
        if route == nil {
            if routeTask == nil { requestRoute(from: location.coordinate, status: "locating") }
        } else {
            updateProgress(at: location)
        }
    }
}
