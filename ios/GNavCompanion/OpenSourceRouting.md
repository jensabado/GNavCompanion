# Open-source routing stack

GNav Companion uses MapLibre Native for the iPhone map and Valhalla for route calculation.

The project has no Google Maps SDK, Google Navigation SDK, or Google API key dependency. The default route endpoint is the public Valhalla demo at:

`https://valhalla1.openstreetmap.de/route`

The app sends motorcycle routing options, including `use_tolls = 0` and `use_highways = 0` when the corresponding switches are enabled. It also sends Valhalla's `exclude_tolls` and `exclude_highways` flags. Hard exclusions depend on the server configuration, so the app displays a warning if the returned route still contains a toll or highway segment.

The public demo server is intended for fair-use testing. For regular personal use, rate limits, or production distribution, set `ValhallaRouteURL` in `Info.plist` to a Valhalla server that you control. MapLibre can also be pointed at a different style URL with `MapStyleURL`.

Because this stack uses OpenStreetMap data, the route can differ from Google Maps and does not include Google's live traffic or private road data. A Google Maps link is used to import the destination coordinates and any recognizable avoid options; it is not a way to read or mirror Google's private active-navigation session.
