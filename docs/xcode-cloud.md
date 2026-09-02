# Xcode Cloud configuration

The committed `SplitBill.xcodeproj` is the source used by Xcode Cloud. `project.yml` remains the editable project definition; regenerate and commit the project after changing targets or build settings.

Create an Xcode Cloud workflow for the `SplitBill` scheme with these actions:

1. Build on the latest stable Xcode image.
2. Test `SplitBillTests` on one current iPhone simulator.
3. Test the critical `SplitBillUITests` signed-out launch flow.
4. Archive on the release branch and distribute to an internal TestFlight group.

Set these values in Xcode Cloud rather than Git:

- Apple Team and signing certificates/profiles.
- `SPLITBILL_API_BASE_URL` for staging or production.
- Final bundle identifiers when the placeholder `com.example` namespace is replaced.

Warnings are errors, the deployment target is iOS 18, and Swift strict concurrency is complete. The post-clone script only regenerates the project when XcodeGen is already present; otherwise it validates the committed project so CI does not rely on an unpinned Homebrew install.
