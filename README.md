# GNav Companion

An iPhone navigation companion and Zepp OS watch display for Amazfit Active 2.

## Current implementation

- Google Navigation SDK for iOS owns the live route, GPS snapping, rerouting, ETA, and turn-by-turn feed.
- The phone map is the Google map and supports Motorbike, Car, Bicycle, and Walk modes.
- `Avoid toll roads` and `Avoid highways` are passed to Google's navigator.
- A Google Maps link can import a destination coordinate and recognizable avoid options.
- The route screen accepts multiple stops, with a Google limit of 25 destinations per route.
- The iPhone publishes a compact navigation state through the existing bridge and HTTPS relay.
- The Zepp side service forwards that state over the normal Zepp BLE channel to the Active 2.
- The watch draws the downsampled Google route polyline and shows the next maneuver, distance, ETA, selected vehicle, and trip status.

The UI and flow are an original G Navigation-style implementation. It does not copy G Navigation source code or assets.

## Important Google setup

The Navigation SDK requires a Google Cloud project with billing enabled, the Navigation SDK for iOS and Maps SDK for iOS enabled, and an API key. Keep the key out of GitHub. Codemagic injects it through the encrypted `GOOGLE_MAPS_API_KEY` environment variable.

Google route availability varies by region and mode. Driving and walking are broadly available; two-wheeler and cycling coverage can vary. If Google reports that a selected mode is unsupported for a destination, choose another mode.

## Build prerequisites

1. Xcode 26 or newer with an iOS 17+ deployment target, or a macOS cloud builder such as Codemagic.
2. A Google Cloud API key restricted to the iOS bundle ID `com.jenn.gnavcompanion`.
3. A Zepp developer account and Zepp App Developer Mode for installing the `.zab` on the Active 2.

## iPhone IPA workflow

The included `gnav-ios-unsigned` Codemagic workflow builds an unsigned `GNavCompanion.ipa`. Import that IPA into Feather/ArcticSign, sign it with the user's certificate, and install it on the iPhone. The Codemagic build itself does not need the Arctic Sign certificate because it intentionally produces an unsigned IPA.

## Zepp workflow

The included `gnav-zepp` workflow builds the watch `.zab`. Install it through Zepp Developer Mode/QR. Arctic Sign signs the iPhone IPA only; it does not sign a Zepp `.zab`.

## Project layout

```text
ios/       Native Swift iPhone app
zepp/      Amazfit Active 2 Zepp OS mini-program
docs/      Architecture and installation notes
```

## Bridge

The iPhone app owns routing and sends `NavigationState` to the Zepp side service. The watch is a glance display: it does not start its own GPS session and does not calculate an independent route.
