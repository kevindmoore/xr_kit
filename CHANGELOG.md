## 0.1.0-dev.1

First development release. Partly verified on the XREAL Aura; see
`doc/decision-record.md`.

* Known platform limit: overlapping panels can be drawn in the wrong order
  in Full Space (Android XR compositor). Documented, with a repro in the
  example (Diagnostics, "Panel draw order") and `tool/panel_draw_order.sh`.
* Fix: `createAnchor` as the app's first tracking call failed on the Aura
  (XR_ERROR_TIME_INVALID, no frame yet). It now starts device tracking and
  waits for the first pose, as `headPose` does.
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
* Experimental panels remember where they were: a closed panel reopens
  where the user left it (in memory, for this run).
  `openExperimentalPanel(pose:, restoreLastPose:)`,
  `experimentalPanelPose(id)` (also for closed panels) and
  `forgetExperimentalPanelPose(id:)`.
* `displayBlendMode()` reports `XrDisplayBlendMode.additive` (see-through
  glasses), `alphaBlend` (opaque headsets) or `noDisplay`.
* Experimental `hitTest(origin, direction)` returns `XrHit`s where a ray
  meets detected real surfaces, nearest first. Bridge schema version 8.
* Experimental model input: `setModelInteraction(instance, movable:,
  tappable:)` lets the user grab, move and tap placed models; taps and
  moves arrive on `modelEvents` as `XrModelEvent`s.
* `openExperimentalPanel(pinToSurfaces: true)`: a panel dragged near a
  detected wall or table sticks to it.
* Experimental `qrCodes()` returns the `XrQrCode`s in view (decoded text,
  center pose, size). Bridge schema version 9.
* `openExperimentalPanel(parent: XrPanelParent.activitySpace)` attaches
  the panel to the activity space, so it stays put when the main panel
  moves; its poses (`pose:`, `experimentalPanelPose`) are then in
  activity space. `XrExperimentalPanel.parent` reports it. Bridge schema
  version 10.
* Persistent anchors (Jetpack XR `Anchor.persist` / `Anchor.load`):
  `createAnchor(pose, persist: true)` sets `XrAnchor.persistentId`;
  `restoreAnchor(id, timeout:)` returns the anchor tracking, or null when
  the room isn't recognised; `unpersistAnchor(id)`, `persistedAnchorIds()`.
  Needs `XrPermission.sceneUnderstanding` (`SCENE_UNDERSTANDING_COARSE`).
* `mainPanelPose(anchorId:)` and `setMainPanelPose(pose, anchorId:)` read
  and move the main panel, in perception space or relative to an anchor.
* `openExperimentalPanel(parent: XrPanelParent.anchor, anchorId:)`
  attaches a panel to an anchor; its poses are in the anchor's space and
  it closes when the anchor is detached. Bridge schema version 11.
* Panels placed `above` or `below` the main panel now leave a 15 cm gap
  (was 5 cm), clear of the system move bars. At 5 cm a toolbar below
  covered the main panel's bar and couldn't be moved on the Aura.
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
