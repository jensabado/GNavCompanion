import CoreLocation
import SwiftUI

struct ContentView: View {
    @StateObject private var engine = NavigationEngine()
    @State private var latitude = "14.8442378"
    @State private var longitude = "120.4736508"
    @State private var destinationTitle = "Destination"
    @State private var routeInput = ""
    @State private var importStatus = ""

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
        VStack(alignment: .leading, spacing: 10) {
            Text("GNAV COMPANION")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            Text("Set your route")
                .font(.title3.weight(.semibold))
            Text("Valhalla + OpenStreetMap · no Google API key")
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
                    .foregroundStyle(engine.routeServerMessage.hasPrefix("Warning") ? .orange : .secondary)
            }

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

            Toggle("Avoid toll roads", isOn: $engine.avoidTolls)
            Toggle("Avoid highways", isOn: $engine.avoidHighways)

            Button {
                guard let lat = Double(latitude), let lon = Double(longitude) else { return }
                engine.startNavigation(latitude: lat, longitude: lon, title: destinationTitle)
            } label: {
                Label("Start motor navigation", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!engine.isNavigationReady)

            if !engine.isNavigationReady {
                Text("Allow Location Access first.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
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
                Label(formatDistance(engine.state.distanceToDestinationMeters), systemImage: "road.lanes")
                Spacer()
                Label(formatTime(engine.state.timeToDestinationSeconds), systemImage: "clock")
                Spacer()
                Button("End") { engine.stopNavigation() }
                    .buttonStyle(.bordered)
            }
            .font(.subheadline.weight(.medium))

            if engine.routeServerMessage.hasPrefix("Warning") {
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
        importStatus = "Destination imported. Check the route options, then tap Start."
    }
}
