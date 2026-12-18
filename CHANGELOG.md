## 0.1.0-dev.1

First development release. Partly verified on the XREAL Aura; see
`doc/decision-record.md`.

* The main panel gets system move and resize handles in Full Space, where
  Android XR draws no window controls of its own.
* Consumer R8 rule so release builds of apps using xr_kit compile.
* Install docs: apps must add `touchscreen|navigation|colorMode` to
  `configChanges`, or the Activity is recreated on XR input changes.
* Experimental `openExperimentalPanel` / `closeExperimentalPanel`: a second
  Flutter engine in its own spatial panel (plan row 06). Verified on the
  Aura in surface and texture mode; may change or be removed.
* The session is created with the non-deprecated
  `Session.create(context, lifecycleOwner = activity)`. It now starts
  asynchronously: the first snapshot can report mode `unknown`, and a
  capability change follows once the session is ready.

* `XrKit` controller with `capabilities()`, `requestFullSpace()`,
  `requestHomeSpace()`, `capabilityChanges` and an idempotent `dispose()`.
* Immutable `XrCapabilities` snapshot that keeps hardware support, current
  state and allowed requests separate.
* Typed `XrException` with `XrErrorCode`.
* Android host built on Jetpack XR SceneCore 1.0.0: one session per attached
  Activity, mode observed through the `SPATIAL_UI` capability.
* Phone fallback: non-XR devices report `isXrDevice == false`, and other
  platforms get `XrCapabilities.unavailable`.
* `FakeXrKitPlatform` in `package:xr_kit/testing/fake_xr_kit_platform.dart`.
* Example app with Panel Lab, Diagnostics and Events.
