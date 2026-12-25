# iPhone build with ArcticSign

The iPhone app is built as an unsigned archive in CodeMagic. ArcticSign then signs the resulting `.ipa` on the iPhone, so a Mac/Xcode signing certificate and provisioning profile are not required in the build job.

## CodeMagic setup

No Google API key or Google Cloud billing variable is required. The workflow uses the open-source MapLibre + Valhalla stack and the default public test endpoints configured in `Info.plist`.

For regular use, change `MapStyleURL` and `ValhallaRouteURL` in `ios/GNavCompanion/Info.plist` to endpoints you control before starting the build.

## Build

1. Connect/import this repository in CodeMagic.
2. Select the `gnav-ios-unsigned` workflow from `codemagic.yaml`.
3. Start the build.
4. Download the artifact named `GNavCompanion.ipa`.

The workflow creates a normal `Payload/GNavCompanion.app` IPA without Apple signing. That is intentional: ArcticSign performs the signing on the iPhone.

## Install on the iPhone

1. Open the downloaded IPA in ArcticSign using its import/open-file option.
2. Choose the ArcticSign certificate/signing method.
3. Sign and install the app.
4. If iOS asks for it, enable Developer Mode and trust the signing identity as instructed by ArcticSign.
5. Open GNav Companion, allow Location access, paste a Google Maps destination link or enter coordinates, select `Avoid toll roads`/`Avoid highways`, and tap `Start motor navigation`.

Keep GNav Companion active while using the Zepp watch companion. The iPhone GPS remains the source of the live position.
