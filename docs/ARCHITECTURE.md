# Architecture

```mermaid
flowchart LR
  A[iPhone GPS] --> B[Google Navigation SDK]
  B --> C[Google map and route feed]
  B --> D[Navigation state]
  D --> E[Local or HTTPS bridge]
  E --> F[Zepp side service]
  F --> G[Active 2 BLE channel]
  G --> H[Watch map and guidance UI]
```

The iPhone owns the route, GPS position, rerouting, and ETA. The watch is a glance display: it does not start its own GPS session and does not calculate an independent route.

## Routing

Google Navigation SDK receives the selected travel mode, destinations, and toll/highway preferences. It emits a turn-by-turn data feed containing the current navigation state, maneuver text, road name, remaining distance, remaining time, and route legs. The app converts that feed into a compact `NavigationState` payload for the watch.

The app supports Motorbike (`twoWheeler`), Car (`driving`), Bicycle (`cycling`), and Walk (`walking`). Google controls route availability by region; the app reports a route error when the selected mode is unavailable.

## Multi-stop routes

The phone creates up to 25 Google navigation waypoints. Google does not automatically advance to the next waypoint, so the app listens for arrival events, calls `continueToNextDestinationWithCompletion`, and resumes guidance for the next stop.

## State payload

The phone publishes `NavigationState` as JSON. The state includes:

- navigation status and selected vehicle;
- number of stops in the active trip;
- current latitude, longitude, and course;
- maneuver name and a normalized maneuver icon key;
- next road name;
- distance to the next step;
- distance and time to the final destination;
- a downsampled Google route polyline.

The watch uses the polyline only as a lightweight vector map. Google map tiles stay on the iPhone and are not copied to the watch.
