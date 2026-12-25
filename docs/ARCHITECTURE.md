# Architecture

```mermaid
flowchart LR
  A[iPhone GPS] --> B[Valhalla route engine]
  B --> C[Navigation engine]
  A --> C
  C --> D[MapLibre map]
  C --> E[Local bridge]
  E --> F[Zepp side service]
  F --> G[Active 2 BLE channel]
  G --> H[Watch map and guidance UI]
```

The iPhone owns the route, GPS position, rerouting, and ETA. MapLibre renders the full map on the phone. The watch is a glance display: it does not start its own GPS session and does not calculate an independent route.

## Routing

Valhalla receives the current iPhone coordinate, destination coordinate, motorcycle costing, and the toll/highway avoidance settings. The response contains a polyline and turn maneuvers. The engine follows the phone GPS along that polyline, reroutes when the phone is sufficiently far from the route, and publishes a downsampled polyline for the watch.

The default endpoint is the public Valhalla demo server for testing. A self-hosted endpoint should be used for regular or production traffic. OpenStreetMap/Valhalla routes are not guaranteed to match Google Maps or include Google's live traffic.

## State payload

The phone publishes `NavigationState` as JSON. The state includes:

- navigation status;
- current latitude, longitude, and course;
- maneuver name and a normalized maneuver icon key;
- next road name;
- distance to the next step;
- distance and time to the final destination;
- a downsampled route polyline.

The watch uses the polyline only as a lightweight vector map. Map tiles stay on the iPhone and are not copied to the watch.
