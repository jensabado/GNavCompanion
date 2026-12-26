import Combine
import CoreLocation
import Foundation
import GoogleNavigation
import UIKit

final class NavigationEngine: NSObject, ObservableObject {
    @Published private(set) var state = NavigationState.idle
    @Published private(set) var isNavigationReady = false
    @Published private(set) var isNavigating = false
    @Published private(set) var routeServerMessage = ""
    @Published var avoidTolls = true
    @Published var avoidHighways = true

    let mapView: GMSMapView

    private let bridge = LocalBridgeServer()
    private let remoteRelay = RemoteRelayClient()
    private let locationManager = CLLocationManager()
    private var sessionId = UUID().uuidString
    private var currentLocation: CLLocation?
    private var currentStops: [RouteStop] = []
    private var activeVehicleMode: VehicleMode = .twoWheeler
    private var arrivedStopIndex = 0
    private var listenersAttached = false
    private var termsPromptInFlight = false
    private let apiKeyMissing: Bool

    override init() {
        let configuredKey = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String
        let normalizedKey = configuredKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        apiKeyMissing = normalizedKey.isEmpty || normalizedKey.hasPrefix("$(")

        mapView = GMSMapView()
        super.init()

        let initialCamera = GMSCameraPosition.camera(
            withLatitude: 14.8442378,
            longitude: 120.4736508,
            zoom: 14
        )
        mapView.camera = initialCamera
        mapView.mapType = .normal
        mapView.settings.compassButton = true
        mapView.isMyLocationEnabled = true
        mapView.cameraMode = .overview

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation

        bridge.start()
        bridge.update(state: state)

        if apiKeyMissing {
            routeServerMessage = "Add GOOGLE_MAPS_API_KEY in Codemagic before building."
        }
        updateAuthorizationState()
    }

    deinit {
        mapView.roadSnappedLocationProvider?.stopUpdatingLocation()
        mapView.navigator?.isGuidanceActive = false
        bridge.stop()
        remoteRelay?.stop()
    }

    func prepare() {
        updateAuthorizationState()

        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestAlwaysAuthorization()
        }

        guard !apiKeyMissing else { return }
        ensureNavigationServices()
    }

    /// Compatibility overload for the original single-destination screen.
    func startNavigation(latitude: Double, longitude: Double, title: String) {
        let stop = RouteStop(latitude: latitude, longitude: longitude, title: title)
        startNavigation(stops: [stop], vehicleMode: .twoWheeler)
    }

    func startNavigation(stops: [RouteStop], vehicleMode: VehicleMode) {
        guard !stops.isEmpty else {
            routeServerMessage = "Add at least one destination."
            return
        }
        guard stops.count <= 25 else {
            routeServerMessage = "Google Navigation supports up to 25 stops per route."
            return
        }
        guard stops.allSatisfy({
            (-90.0...90.0).contains($0.latitude) && (-180.0...180.0).contains($0.longitude)
        }) else {
            routeServerMessage = "One of the destination coordinates is invalid."
            return
        }
        guard !apiKeyMissing else {
            routeServerMessage = "Add GOOGLE_MAPS_API_KEY in Codemagic before starting navigation."
            return
        }
        guard isNavigationReady, let navigator = mapView.navigator else {
            routeServerMessage = "Accept the Google Navigation terms and allow Location Access first."
            prepare()
            return
        }

        let waypoints = stops.compactMap {
            GMSNavigationWaypoint(location: $0.coordinate, title: $0.title)
        }
        guard waypoints.count == stops.count else {
            routeServerMessage = "Could not create one of the Google route stops."
            return
        }

        currentStops = stops
        activeVehicleMode = vehicleMode
        arrivedStopIndex = 0
        sessionId = UUID().uuidString
        isNavigating = true
        routeServerMessage = "Google Navigation SDK · \(vehicleMode.title)"

        mapView.travelMode = googleTravelMode(for: vehicleMode)
        navigator.avoidsTolls = avoidTolls
        navigator.avoidsHighways = avoidHighways
        navigator.stopGuidanceAtArrival = true
        navigator.clearDestinations()
        mapView.isNavigationEnabled = true
        mapView.cameraMode = .following

        UIApplication.shared.isIdleTimerDisabled = true
        remoteRelay?.start()
        mapView.roadSnappedLocationProvider?.allowsBackgroundLocationUpdates = true
        mapView.roadSnappedLocationProvider?.startUpdatingLocation()

        publish(
            status: "locating",
            maneuver: "straight",
            maneuverLabel: "LOCATING GPS",
            roadName: "Preparing Google route",
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: []
        )

        navigator.setDestinations(waypoints) { [weak self] routeDescription, error in
            guard let self, self.isNavigating else { return }

            guard routeDescription?.routeStatus == .OK else {
                let status = routeDescription.map { String(describing: $0.routeStatus) } ?? "unknown"
                let detail = error?.localizedDescription ?? "Google returned route status: \(status)."
                self.routeServerMessage = self.friendlyError(detail)
                self.isNavigating = false
                self.mapView.roadSnappedLocationProvider?.stopUpdatingLocation()
                UIApplication.shared.isIdleTimerDisabled = false
                self.publish(
                    status: "error",
                    maneuverLabel: "ROUTE ERROR",
                    roadName: self.routeServerMessage,
                    routePoints: []
                )
                return
            }

            self.routeServerMessage = "Google route ready · \(self.activeVehicleMode.title)"
            navigator.isGuidanceActive = true
            self.publishFromNavigator()
        }
    }

    func stopNavigation() {
        mapView.navigator?.isGuidanceActive = false
        mapView.navigator?.clearDestinations()
        mapView.roadSnappedLocationProvider?.stopUpdatingLocation()

        isNavigating = false
        currentStops.removeAll()
        arrivedStopIndex = 0
        UIApplication.shared.isIdleTimerDisabled = false
        publish(status: "idle", maneuver: "straight", maneuverLabel: "READY", roadName: "", routePoints: [])
        remoteRelay?.stop()
        mapView.cameraMode = .overview
    }

    private func ensureNavigationServices() {
        guard !termsPromptInFlight else { return }

        if GMSNavigationServices.areTermsAndConditionsAccepted() {
            attachNavigationListeners()
            return
        }

        termsPromptInFlight = true
        let options = GMSNavigationTermsAndConditionsOptions(companyName: "Jenn Personal")
        GMSNavigationServices.showTermsAndConditionsDialogIfNeeded(with: options) { [weak self] accepted in
            DispatchQueue.main.async {
                guard let self else { return }
                self.termsPromptInFlight = false
                if accepted {
                    self.attachNavigationListeners()
                } else {
                    self.routeServerMessage = "Google Navigation terms must be accepted to navigate."
                    self.updateAuthorizationState()
                }
            }
        }
    }

    private func attachNavigationListeners() {
        mapView.isNavigationEnabled = true
        guard let navigator = mapView.navigator,
              let locationProvider = mapView.roadSnappedLocationProvider else {
            routeServerMessage = "Google Navigation services are still loading."
            updateAuthorizationState()
            return
        }

        if !listenersAttached {
            navigator.add(self)
            locationProvider.add(self)
            navigator.timeUpdateThreshold = 1
            navigator.distanceUpdateThreshold = 5
            navigator.sendsBackgroundNotifications = false
            listenersAttached = true
        }

        updateAuthorizationState()
    }

    private func updateAuthorizationState() {
        let authorized = locationManager.authorizationStatus == .authorizedAlways
            || locationManager.authorizationStatus == .authorizedWhenInUse
        isNavigationReady = authorized && !apiKeyMissing && mapView.navigator != nil
    }

    private func googleTravelMode(for mode: VehicleMode) -> GMSNavigationTravelMode {
        switch mode {
        case .twoWheeler: return .twoWheeler
        case .driving: return .driving
        case .cycling: return .cycling
        case .walking: return .walking
        }
    }

    private func publishFromNavigator() {
        guard let navigator = mapView.navigator else { return }
        let distance = finiteMeasurement(navigator.distanceToNextDestination)
        let time = finiteMeasurement(navigator.timeToNextDestination)
        publish(
            status: "enroute",
            maneuver: "straight",
            maneuverLabel: "FOLLOW ROUTE",
            roadName: currentStops.first?.title ?? activeVehicleMode.title,
            distanceToStepMeters: distance,
            distanceToDestinationMeters: distance,
            timeToDestinationSeconds: time,
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: routePointsForWatch()
        )
    }

    private func publishFromNavInfo(_ navInfo: GMSNavigationNavInfo) {
        let status: String
        switch navInfo.navState {
        case .enroute: status = "enroute"
        case .rerouting: status = "rerouting"
        case .stopped: status = "stopped"
        @unknown default: status = "rerouting"
        }

        let step = navInfo.currentStep
        let display = maneuverDisplay(for: step)
        publish(
            status: status,
            maneuver: display.key,
            maneuverLabel: display.label,
            roadName: step?.simpleRoadName.isEmpty == false ? step!.simpleRoadName : "Continue",
            distanceToStepMeters: finiteMeasurement(navInfo.distanceToCurrentStepMeters),
            distanceToDestinationMeters: finiteMeasurement(navInfo.distanceToFinalDestinationMeters),
            timeToDestinationSeconds: finiteMeasurement(navInfo.timeToFinalDestinationSeconds),
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: routePointsForWatch()
        )
        updateMapCamera(currentLocation)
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
        next.vehicleMode = activeVehicleMode.rawValue
        next.stopCount = currentStops.count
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

    private func publishLocation(_ location: CLLocation) {
        var next = state
        next.updatedAt = Date().timeIntervalSince1970
        next.latitude = location.coordinate.latitude
        next.longitude = location.coordinate.longitude
        if location.course >= 0 { next.course = location.course }
        state = next
        bridge.update(state: next)
        remoteRelay?.update(state: next)
    }

    private func routePointsForWatch() -> [RoutePoint] {
        guard let legs = mapView.navigator?.routeLegs else { return [] }

        var points: [RoutePoint] = []
        for leg in legs {
            guard let path = leg.path else { continue }
            let count = Int(path.count())
            guard count > 0 else { continue }
            for index in 0..<count {
                let coordinate = path.coordinate(at: UInt(index))
                points.append(RoutePoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
            }
        }

        guard points.count > 160 else { return points }
        let stride = max(1, Int(ceil(Double(points.count) / 160.0)))
        var result: [RoutePoint] = []
        for index in Swift.stride(from: 0, to: points.count, by: stride) {
            result.append(points[index])
        }
        if let last = points.last,
           result.last?.latitude != last.latitude || result.last?.longitude != last.longitude {
            result.append(last)
        }
        return result
    }

    private func maneuverDisplay(for step: GMSNavigationStepInfo?) -> (key: String, label: String) {
        guard let step else { return ("straight", "STRAIGHT") }
        let text = "\(step.fullInstructionText) \(String(describing: step.maneuver))"
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")

        if text.contains("u-turn") || text.contains("uturn") { return ("u-turn", "U-TURN") }
        if text.contains("roundabout") { return ("roundabout", "ROUNDABOUT") }
        if text.contains("left") { return ("left", "TURN LEFT") }
        if text.contains("right") { return ("right", "TURN RIGHT") }
        if text.contains("merge") || text.contains("ramp") { return ("merge", "MERGE") }
        if text.contains("destination") { return ("destination", "ARRIVE") }
        return ("straight", "STRAIGHT")
    }

    private func finishArrival(at location: CLLocation?) {
        isNavigating = false
        mapView.roadSnappedLocationProvider?.stopUpdatingLocation()
        mapView.navigator?.isGuidanceActive = false
        UIApplication.shared.isIdleTimerDisabled = false
        publish(
            status: "arrived",
            maneuver: "destination",
            maneuverLabel: "ARRIVED",
            roadName: currentStops.last?.title ?? "Destination",
            coordinate: location?.coordinate ?? currentLocation?.coordinate,
            course: location?.course ?? currentLocation?.course,
            routePoints: routePointsForWatch()
        )
    }

    private func finiteMeasurement(_ value: Double) -> Double {
        value.isFinite && value < Double.greatestFiniteMagnitude / 2 ? max(0, value) : 0
    }

    private func friendlyError(_ value: String) -> String {
        let message = value.replacingOccurrences(of: "\n", with: " ")
        return message.count > 180 ? String(message.prefix(180)) + "…" : message
    }

    private func updateMapCamera(_ location: CLLocation?) {
        guard let location else { return }
        if mapView.isNavigationEnabled {
            mapView.cameraMode = .following
        } else {
            mapView.animate(toLocation: location.coordinate)
        }
    }
}

extension NavigationEngine: GMSNavigatorListener {
    func navigator(_ navigator: GMSNavigator, didUpdate navInfo: GMSNavigationNavInfo) {
        publishFromNavInfo(navInfo)
    }

    func navigator(_ navigator: GMSNavigator, didArriveAt waypoint: GMSNavigationWaypoint) {
        guard isNavigating else { return }

        arrivedStopIndex += 1
        guard arrivedStopIndex < currentStops.count else {
            finishArrival(at: currentLocation)
            return
        }

        let nextStop = currentStops[arrivedStopIndex]
        publish(
            status: "enroute",
            maneuver: "straight",
            maneuverLabel: "NEXT STOP",
            roadName: nextStop.title,
            distanceToDestinationMeters: finiteMeasurement(navigator.distanceToNextDestination),
            timeToDestinationSeconds: finiteMeasurement(navigator.timeToNextDestination),
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: routePointsForWatch()
        )

        navigator.continueToNextDestinationWithCompletion { [weak self] _, status in
            guard let self else { return }
            if status == .OK {
                navigator.isGuidanceActive = true
                self.routeServerMessage = "Continuing to stop \(self.arrivedStopIndex + 1) of \(self.currentStops.count)."
                self.publishFromNavigator()
            } else {
                self.routeServerMessage = "Could not continue to the next stop: \(status)."
                self.publish(status: "error", maneuverLabel: "STOP ERROR", roadName: self.routeServerMessage)
            }
        }
    }

    func navigatorDidChangeRoute(_ navigator: GMSNavigator) {
        guard isNavigating else { return }
        publish(
            status: state.status,
            maneuver: state.maneuver,
            maneuverLabel: state.maneuverLabel,
            roadName: state.roadName,
            distanceToStepMeters: state.distanceToStepMeters,
            distanceToDestinationMeters: finiteMeasurement(navigator.distanceToNextDestination),
            timeToDestinationSeconds: finiteMeasurement(navigator.timeToNextDestination),
            coordinate: currentLocation?.coordinate,
            course: currentLocation?.course,
            routePoints: routePointsForWatch()
        )
    }
}

extension NavigationEngine: GMSRoadSnappedLocationProviderListener {
    func locationProvider(_ locationProvider: GMSRoadSnappedLocationProvider, didUpdate location: CLLocation) {
        currentLocation = location
        updateMapCamera(location)
        publishLocation(location)
    }
}

extension NavigationEngine: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        updateAuthorizationState()
        if manager.authorizationStatus == .authorizedAlways
            || manager.authorizationStatus == .authorizedWhenInUse {
            ensureNavigationServices()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        routeServerMessage = "GPS error: \(error.localizedDescription)"
        if isNavigating {
            publish(status: "error", maneuverLabel: "GPS ERROR", roadName: routeServerMessage)
        }
    }
}
