# GNav Companion

An iPhone navigation companion and Zepp OS watch display for Amazfit Active 2.

## Current implementation

- The iPhone supplies the live GPS position.
- MapLibre Native renders the iPhone map.
- Valhalla calculates motorcycle routes from OpenStreetMap data.
- `Avoid tolls` and `Avoid highways` are sent on the initial route and every reroute.
- A Google Maps link can import a destination coordinate and recognizable avoid options, but the app cannot read the separate Google Maps app's private active-navigation session.
- The iPhone publishes a compact navigation state through the local bridge.
- The Zepp side service forwards that state over the normal Zepp BLE channel to the Active 2.
- The watch draws the route polyline with the pointer in the lower map area and shows the next maneuver, distance, ETA, and trip status.

The UI and flow are an original G Navigation-style implementation. It does not copy G Navigation source code or assets.

## Routing limitations

The open-source route can differ from Google Maps because it uses OpenStreetMap data and Valhalla's routing logic. It does not include Google's live traffic, private road data, or exact Google route branch. The app sends both soft avoidance preferences and hard exclusion flags; hard exclusions require the Valhalla server to allow them, so the app warns when the returned route still contains a toll or highway segment.

See [ios/GNavCompanion/OpenSourceRouting.md](ios/GNavCompanion/OpenSourceRouting.md) for the endpoint and self-hosting notes.

## Build prerequisites

1. Xcode 26 or newer with an iOS 17+ deployment target, or a macOS cloud builder such as CodeMagic.
2. Network access to a MapLibre style and a Valhalla route endpoint. The project defaults to public demo endpoints for testing.
3. A Zepp developer account and Zepp App Developer Mode for installing the `.zab` on the Active 2.

No Google Cloud project, Google Maps API key, or Google billing account is required by this version.

## iPhone IPA workflow

The included `gnav-ios-unsigned` CodeMagic workflow builds an unsigned `GNavCompanion.ipa`. Import that IPA into ArcticSign, sign it with the user's certificate, and install it on the iPhone. See [docs/ARCTICSIGN.md](docs/ARCTICSIGN.md).

## Project layout

```text
ios/       Native Swift iPhone app
zepp/      Amazfit Active 2 Zepp OS mini-program
docs/      Architecture and installation notes
```

## Local bridge

The iPhone app listens on the local bridge used by the Zepp companion. The Zepp side service polls `/v1/state` while the watch app is active. The watch protocol remains unchanged by the open-source routing migration.
