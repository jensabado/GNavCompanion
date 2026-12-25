import MapLibre
import SwiftUI

struct MapLibreMapView: UIViewRepresentable {
    let mapView: MLNMapView

    func makeUIView(context: Context) -> MLNMapView {
        mapView
    }

    func updateUIView(_ uiView: MLNMapView, context: Context) {}
}
