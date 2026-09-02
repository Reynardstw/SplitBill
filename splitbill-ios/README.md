# SplitBill iOS

Native SwiftUI client targeting iOS 18 with Swift 6 complete strict concurrency, Observation, async networking, Keychain token storage, and on-device Vision OCR.

## Open and run

1. Open `SplitBill.xcodeproj` in the latest stable Xcode.
2. Select a signing team only when running on a physical device; simulator builds do not need one.
3. Start the backend and set `SPLITBILL_API_BASE_URL` in `project.yml` or override the build setting in your CI configuration.
4. Regenerate the project with `xcodegen generate` after changing `project.yml`, then commit the resulting project file.

The default URL is `http://127.0.0.1:8080/api/v1`. A physical iPhone cannot use the Mac's loopback address; point it at the Mac's LAN address or a staging HTTPS endpoint.

## Tests

Run the `SplitBill` scheme's unit and UI tests from Xcode. The UI test uses an explicit launch argument to start signed out and does not depend on a developer's Keychain state.

Camera receipt scans use VisionKit, stay on-device, and are converted to transient `Data`. The app does not upload or persist receipt images by default. OCR output must be reviewed and explicitly confirmed before expense creation is enabled.
