import GoogleNavigation
import SwiftUI

// Kept under the old filename so existing Xcode project references stay stable.
struct MapLibreMapView: UIViewRepresentable {
    let mapView: GMSMapView

    func makeUIView(context: Context) -> GMSMapView {
        mapView
    }

    func updateUIView(_ uiView: GMSMapView, context: Context) {}
}
