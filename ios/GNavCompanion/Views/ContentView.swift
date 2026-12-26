import CoreLocation
import SwiftUI

struct ContentView: View {
    @StateObject private var engine = NavigationEngine()
    @State private var selectedVehicle: VehicleMode = .twoWheeler
    @State private var latitude = "14.8442378"
    @State private var longitude = "120.4736508"
    @State private var destinationTitle = "Destination"
    @State private var routeInput = ""
    @State private var importStatus = ""
    @State private var stops: [RouteStop] = []

    var body: some View {
        ZStack(alignment: .bottom) {
            MapLibreMapView(mapView: engine.mapView)
                .ignoresSafeArea()
                .background(Color.black)

            if engine.isNavigating || engine.state.status == "rerouting" {
                activeCard
            } else {
                setupCard
            }
        }
        .onAppear { engine.prepare() }
        .onOpenURL { url in
            importDestination(from: url.absoluteString)
        }
        .preferredColorScheme(.dark)
    }

    private var setupCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("GNAV COMPANION")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text("Set your Google route")
                    .font(.title3.weight(.semibold))
                Text("Google Navigation SDK · Phone route mirrored to Active 2")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    TextField("Paste Google Maps link or lat,long", text: $routeInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    Button {
                        importDestination(from: routeInput)
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(routeInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !importStatus.isEmpty {
                    Text(importStatus)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !engine.routeServerMessage.isEmpty {
                    Text(engine.routeServerMessage)
                        .font(.footnote)
                        .foregroundStyle(engine.routeServerMessage.contains("API_KEY") ? Color.orange : Color.secondary)
                }

                Picker("Vehicle", selection: $selectedVehicle) {
                    ForEach(VehicleMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.icon).tag(mode)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    TextField("Latitude", text: $latitude)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                    TextField("Longitude", text: $longitude)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                }
                TextField("Destination name", text: $destinationTitle)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button {
                        appendDraftStop()
                    } label: {
                        Label("Add stop", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Text("\(stops.count) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !stops.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Stops in order")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        ForEach(stops) { stop in
                            HStack(spacing: 8) {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundStyle(.blue)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(stop.title)
                                        .font(.subheadline.weight(.medium))
                                    Text(String(format: "%.5f, %.5f", stop.latitude, stop.longitude))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    stops.removeAll { $0.id == stop.id }
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                }

                Toggle("Avoid toll roads", isOn: $engine.avoidTolls)
                Toggle("Avoid highways", isOn: $engine.avoidHighways)

                Button {
                    startRoute()
                } label: {
                    Label("Start \(selectedVehicle.title.lowercased()) navigation", systemImage: selectedVehicle.icon)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!engine.isNavigationReady)

                if !engine.isNavigationReady {
                    Text("Allow Location Access and add the Google API key first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(18)
        }
        .frame(maxHeight: 600)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding()
    }

    private var activeCard: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.state.maneuverLabel)
                        .font(.title2.weight(.bold))
                    Text(engine.state.roadName.isEmpty ? "Continue" : engine.state.roadName)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(formatDistance(engine.state.distanceToStepMeters))
                    .font(.title2.monospacedDigit().weight(.bold))
            }
            HStack {
                Label(VehicleMode(rawValue: engine.state.vehicleMode)?.title ?? "Vehicle", systemImage: "steeringwheel")
                Spacer()
                if engine.state.stopCount > 1 {
                    Label("\(engine.state.stopCount) stops", systemImage: "mappin.and.ellipse")
                    Spacer()
                }
                Label(formatDistance(engine.state.distanceToDestinationMeters), systemImage: "road.lanes")
                Spacer()
                Label(formatTime(engine.state.timeToDestinationSeconds), systemImage: "clock")
                Spacer()
                Button("End") { engine.stopNavigation() }
                    .buttonStyle(.bordered)
            }
            .font(.subheadline.weight(.medium))

            if engine.routeServerMessage.hasPrefix("Warning") || engine.state.status == "error" {
                Text(engine.routeServerMessage)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding()
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int(meters.rounded())) m" }
        return String(format: "%.1f km", meters / 1000)
    }

    private func formatTime(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    private func draftStop() -> RouteStop? {
        guard let lat = Double(latitude), let lon = Double(longitude) else { return nil }
        guard (-90.0...90.0).contains(lat), (-180.0...180.0).contains(lon) else { return nil }
        return RouteStop(latitude: lat, longitude: lon, title: destinationTitle)
    }

    private func appendDraftStop() {
        guard let stop = draftStop() else {
            importStatus = "Enter valid latitude and longitude first."
            return
        }
        stops.append(stop)
        importStatus = "Stop \(stops.count) added. Add another stop or start the route."
        latitude = ""
        longitude = ""
        destinationTitle = "Stop \(stops.count + 1)"
    }

    private func startRoute() {
        var routeStops = stops
        if let draft = draftStop() {
            routeStops.append(draft)
        }
        guard !routeStops.isEmpty else {
            importStatus = "Enter a destination or add a stop first."
            return
        }
        engine.startNavigation(stops: routeStops, vehicleMode: selectedVehicle)
    }

    private func importDestination(from value: String) {
        guard let imported = GoogleMapsLinkParser.parse(value) else {
            importStatus = "Hindi mahanap ang coordinates. Gumamit ng direct Maps link o lat,long."
            return
        }

        latitude = String(format: "%.7f", imported.coordinate.latitude)
        longitude = String(format: "%.7f", imported.coordinate.longitude)
        if let title = imported.title, !title.isEmpty {
            destinationTitle = title
        }
        if let avoidTolls = imported.avoidTolls { engine.avoidTolls = avoidTolls }
        if let avoidHighways = imported.avoidHighways { engine.avoidHighways = avoidHighways }
        importStatus = "Destination imported. Check the vehicle and route options, then tap Start."
    }
}
