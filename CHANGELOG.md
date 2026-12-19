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
* `openExperimentalPanel` takes `placement` (`XrPanelPlacement.right`,
  `left`, `above`, `below`) and `widthPx` / `heightPx`
  (`kXrPanelMinPx`..`kXrPanelMaxPx`, range-checked). A short panel below
  the main one works as an orbiter-style toolbar. `XrExperimentalPanel`
  reports its `placement`.
* Several experimental panels at once: `openExperimentalPanel(id: …)`
  keys each panel (default `kXrDefaultPanelId`). Reusing an open id
  replaces that panel; up to `kXrMaxExperimentalPanels` (4) can be open.
  `closeExperimentalPanel(id: …)` closes one, and no id closes all.
  `XrExperimentalPanel` reports its `id`.
* Experimental head pose and anchors (ARCore for Jetpack XR):
  `requestPermission` / `hasPermission` (`XrPermission.headTracking`,
  `sceneUnderstanding`), `headPose()`, `createAnchor`, `anchor`,
  `detachAnchor`. Pose types `XrPose`, `XrVector3`, `XrQuaternion`,
  `XrTrackedPose`, `XrAnchor`, `XrTrackingState`. Bridge schema version 3.
  `createAnchor(pose, label:)` shows a text marker at the anchor. The
  first `headPose()` waits up to 2 s for tracking to start, so it doesn't
  return the zero pose the device reports at first.
  Showing a marker turns off SceneCore's panel depth testing for the
  scene, which stops markers flickering on the Aura.
* Experimental hand tracking: `hand(XrHandSide)` returns an `XrHand` with
  all 26 joint poses (`XrHandJoint`) while tracked, plus `pinchDistance`
  and `isPinching()`. Needs `XrPermission.handTracking`.
* Experimental spatial sound: `loadSound(asset:|path:)`, `playSound` at the
  main panel or at an anchor (`anchorId:`), with `volume` and `loop`,
  `stopSound`, `unloadSound`. `XrSoundStream.spatial` reports whether the
  system placed it in space. New error code `XrErrorCode.notFound`. Bridge
  schema version 4.
* Experimental 3D models: `loadModel(asset:|path:)` (glTF 2.0),
  `placeModel` at a perception-space pose or relative to an anchor
  (`anchorId:`, follows it and goes when it is detached), with `scale`;
  `moveModel`, `removeModel`, `unloadModel`. `XrModelInstance.size` is the
  bounding box. Placing needs Full Space. Bridge schema version 5.
* Experimental surfaces: `planes()` returns `XrPlane`s (type, label,
  center pose, size, outline) from ARCore plane detection. Needs
  `XrPermission.sceneUnderstanding`. Bridge schema version 6.
* Experimental environment: `setEnvironment(XrModel?)` surrounds the
  user with a loaded model; `setPassthroughOpacity(double?)` and
  `passthroughOpacity()`. Full Space only. Sample `room.glb` from
  `tool/make_cube.dart`. Bridge schema version 7.
* `setPanelDepthTest(bool)` makes panel depth testing the app's choice;
  without it, the first anchor marker still turns it off.
* `doc/feature-matrix.md` tracks each Jetpack XR feature and its status.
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
