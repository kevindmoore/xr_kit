# xr_kit decision record

Section 2 of the plan asks for a short record of the host architecture,
supported interactions and failures, completed before the scope expands.
Status: **single-panel milestone met on the Aura** (2026-12-18). Profile-mode
performance is deferred at the owner's request.

## 1. Reuse decision (plan row 01)

**Decision:** independent minimal Kotlin host (the plan's third route:
build conflicts dominate).

Baseline, run 2026-12-18 on `flutter_xr` commit `fce6778` (0.0.6,
2025-12-08), example unchanged:

| Step | Result |
| --- | --- |
| Build as published on Flutter 3.50.1 | **Fails.** Gradle 8.14 is below Flutter's minimum of 9.3.1 |
| Bump Gradle to 9.5.0, AGP to 9.3.1, Kotlin to 2.4.20 | **Fails.** Its build scripts use the `kotlinOptions` DSL that AGP 9 removed; further repairs would touch every build file |
| Native dependencies | Jetpack XR `1.0.0-alpha05` (runtime, scenecore, compose) plus Compose BOM 2024.02. The alphas predate the 1.0.0 API used here |
| Architecture | Launches its own `FlutterXRHostActivity` (474 lines) with a cached `FlutterEngine`, re-hosting a `FlutterView` inside a Compose `Subspace` with orbiters. xr_kit instead keeps the app's own Activity and window |

Stopped there rather than spend the one-day time box porting alpha-era code
that xr_kit would not reuse. The separate stock-Flutter-app comparison
was not run; it mainly serves the deferred performance measurements.

- Reasons: xr_kit needs a typed, versioned bridge, a fake backend and
  lifecycle-safe session ownership. The `flutter_xr` author describes it as
  a proof of concept. Jetpack XR SceneCore reached a stable 1.0.0 in
  October 2026, so a small host directly on the stable API was cheaper than
  adapting older code.
- No `flutter_xr` code is included, so there are no MIT notices to
  preserve.

## 2. Pinned version matrix

| Component | Version |
| --- | --- |
| Flutter / Dart | 3.50.1 stable / 3.14.0 |
| JDK | 27.0.1 (Homebrew OpenJDK, set by `flutter config --jdk-dir`). Gradle warns it is newer than known-valid but builds. CI uses 17 |
| Gradle | 9.5.0 |
| Android Gradle Plugin | 9.3.1 |
| Kotlin | 2.4.20 (plugin and app) |
| compileSdk / minSdk | 36 / 24 |
| Jetpack XR SceneCore / Runtime | 1.0.0 / 1.0.0 (pulls ARCore for Jetpack XR 1.0.0) |
| kotlinx-coroutines-android | 1.11.0 |
| Pigeon | 29.2.0 (exact pin) |
| Compose | not used |
| Aura firmware | `UXP4.261012.001.O5` ("Android XR Puck", Android 14 / SDK 34), recorded 2026-12-18 |

## 3. Host architecture (as built)

- One `XrKitPlugin` per engine. It implements `ActivityAware` and creates one
  `androidx.xr.runtime.Session` per attached Activity via
  `Session.create(activity)`.
- The Flutter UI stays in the Activity's own window, which is the main
  panel in Full Space. There is no FlutterView re-hosting, no Compose and no
  second engine.
- The mode is observed through `scene.addSpatialCapabilitiesChangedListener`:
  `SPATIAL_UI` present means Full Space, absent means Home Space.
- Transitions use `scene.requestFullSpace()` and `scene.requestHomeSpace()`.
  The `*Mode` variants are deprecated and restricted.
- Consumers need one manifest change: `touchscreen|navigation|colorMode`
  in the Activity's `configChanges`, so XR input changes don't recreate
  the Activity (see section 4). The plugin manifest declares
  `android.software.xr.api.spatial` with `required="false"`.

## 4. Evidence so far

| Check | Device | Result |
| --- | --- | --- |
| Capability query, phone fallback, typed `unsupported` errors | Pixel 5, Android 14 | Pass (integration test) |
| Repeated controller create and dispose (10×) | Pixel 5 | Pass (integration test) |
| Suspend/resume, 5 cycles, same Activity instance | Pixel 5, screen locked | No crashes or errors. Rendering not visually verified |
| Cold start after force-stop, 3× | Pixel 5, screen locked | New process and Activity each time, no crashes. Rendering not visually verified |
| Activity recreation by configuration change | Pixel 5 | **Not exercised.** Changing `settings` over adb did not push a configuration change |
| Fresh consumer app integrates from the README | Mac build | Pass: analyze, widget tests with the fake, APK build |
| Capability query: spatial v4, OpenXR v65538, hand tracking present | XREAL Aura | Pass (integration test) |
| `Session.create` succeeds, starts in Home Space | XREAL Aura | Pass (integration test) |
| 10 Home ↔ Full round trips via `capabilityChanges` | XREAL Aura | Pass. Exactly 20 alternating events, no duplicates. First Full 523 ms, typical 1.35–1.45 s, worst 2.54 s |
| Activity recreated by mode changes | XREAL Aura | No: 1 create, 0 destroys across 20 transitions (`wm_on_*` event log) |
| Crashes or `XrKit` warnings during the run | XREAL Aura | None |
| Input in the panel: typing with the system keyboard, buttons, scrolling, tab bar | XREAL Aura, hands-on | Pass |
| Text, count and scroll survive Home → Full → Home | XREAL Aura, hands-on | Pass |
| Move and resize in Home Space | XREAL Aura, hands-on | Pass (system window controls) |
| Move and resize in Full Space | XREAL Aura, hands-on | Failed at first: the system draws no controls on the main panel there. **Pass** once xr_kit added `MovableComponent.createSystemMovable` and `ResizableComponent` to `MainPanelEntity` |
| Activity recreated on entering Full Space (2026-12-18, second session) | XREAL Aura | **Found and fixed.** `wm_relaunch_resume_activity` flags `60` = locale, touchscreen, keyboard, keyboardHidden. Flutter's template lacks `touchscreen`, so the Activity and its engine were destroyed, resetting Dart state. Probably triggered by the glasses being put on or taken off around the request; not seen in the earlier 10 round trips. Adding `touchscreen\|navigation\|colorMode` to `configChanges`: 3 round trips, 0 relaunches. Consumers must make the same change (README, Install) |
| Suspend/resume 5×, cold start 2× (`tool/aura_lifecycle.sh`) | XREAL Aura | Pass. Suspend keeps the plugin attached (no re-attach). Each cold start attaches once and adds exactly 2 panel controls. No warnings or crashes |
| Release build with R8 | Mac build | Failed at first on missing `com.android.extensions.xr` classes (device-provided). **Pass** with `-dontwarn` in `android/consumer-rules.pro`. arm64 release APK: 24.6 MB, about 7 MB from Jetpack XR |
| Full Space looks different from Home Space | XREAL Aura, hands-on | Barely. On see-through glasses the only visible change is the missing window controls |

Run the Aura check with
`flutter test integration_test -d <serial> --dart-define=XR_ROUND_TRIPS=10`.

## 5. Open questions for the Aura

Answered on 2026-12-18 (firmware `UXP4.261012.001.O5`):

1. The spatial feature is declared at version 4.
2. `Session.create` succeeds.
3. Full Space exists and `SPATIAL_UI` toggles as expected.
4. No. In Full Space the main panel has no system move or resize
   controls, so xr_kit adds them. Confirmed working on the Aura.
5. Input reaches Flutter correctly in Home Space, including after a resize.
6. Mode changes do not recreate the Activity, and Panel Lab state survives
   the round trip (confirmed by eye), **provided** the Activity handles
   `touchscreen|navigation|colorMode` in `configChanges` (section 4).
   xr_kit now logs a warning at startup when those are missing.

Still open:

7. Row 06, second panel (2026-12-18): **works.** A second engine from a
   `FlutterEngineGroup`, its `FlutterView` hosted in a `PanelEntity`
   parented to the main panel, renders in both surface and texture mode.
   First frame in 1.39 s (surface) and 1.38 s (texture). PSS rose about
   135 MB while open (debug build, so an upper bound) and returned to
   baseline on close. Hands-on: separate state, its own keyboard focus and
   typing, taps land, and the panel can be moved. No Activity relaunches.
   Limits to publish before any widget-per-panel API: one extra panel,
   Full Space only, separate isolate (no shared Dart objects; use a
   channel or storage to talk between panels), and each panel costs an
   engine's memory.
8. `Session.create(activity)` is deprecated in Jetpack XR 1.0.0 in favour
   of `Session.create(context, coroutineContext, lifecycleOwner)`. Moving
   changes how the session follows the Activity lifecycle, so it needs a
   hardware lifecycle run (`tool/aura_lifecycle.sh`) before switching.
   2026-12-18: switched in code (the new call is suspend, so the session
   now opens on the plugin's main scope, and a generation counter drops
   results for a detached Activity). Kotlin tests pass and the example
   builds. Verified on the Aura the same day: lifecycle script clean
   (3 attaches, 2 controls each, no warnings or crashes; session ready
   about 1.6 s after attach), and all 4 integration tests pass with 10
   round trips (20 events, alternating, about 1.35–1.4 s per switch) and
   both second-panel modes (first frame 1.44 s / 1.41 s). **Resolved.**
9. Section 6, mock Jarvis card (`jarvis_mock/`): built from the README
   alone with no native code; 5 widget tests pass. On the Aura
   (2026-12-18): mic, streamed answer, dismiss/show and Home ↔ Full all
   work, with one Activity attach and no relaunch. Hands-on note: Full
   Space looks the same as Home Space for a single-panel app, because on
   the Aura's see-through display there is no environment to swap and the
   panel keeps its pose. See open item 10.
10. Full Space had no visible payoff in the examples. The example now
    opens the second panel on entering Full Space (Diagnostics switch,
    on by default, skipped during the round-trip check). Confirmed on the
    Aura 2026-12-18: the panel appears on entry, closes on Home Space,
    and stays closed with the switch off.
11. Orbiters (plan section 5, "Next"). SceneCore 1.0 has no orbiter type;
    `Orbiter` exists only in Compose for XR. xr_kit instead places the
    extra panel against an edge of the main panel (`placement`) at a
    chosen size, computed from both panels' real sizes in meters. Verified
    on the Aura 2026-12-19: integration test opens right, left, above and
    below back to back (each open replaces the last; first frame about
    1.4 s, 1.17 s for the 640x160 toolbar). Hands-on: the toolbar appears
    under the main panel, its buttons respond, it follows when the main
    panel moves, and left/above place correctly.
12. Camera for Jarvis (plan section 5, early investigation), using the
    separate `camera_probe/` app on Flutter's `camera` package (CameraX).
    Aura, 2026-12-19:
    - The system has 7 cameras; a third-party app sees 2: `0` back and
      `1` front, both sensor orientation 0°.
    - Camera 0 is the world-facing camera and works with the `CAMERA`
      permission: 1280x720 stills, upright, no EXIF rotation; a live
      640x480 YUV stream at about 30 fps.
    - The first capture straight after the permission grant was solid
      black (mean luma 0.00). Later captures were real. Callers should
      reject a black frame and retry.
    - Camera 1 is Android XR's avatar camera, not a lens: it asks to show
      the user's avatar and returns a placeholder icon when declined.
    - Denial is reported as `CameraAccessDenied`. After revoking the
      permission with `pm revoke` the app restarted and the next capture
      succeeded after the user allowed it again.
    - The `camera` package's `CameraPreview` widget shows the live preview
      rotated 90° on the Aura (it assumes a portrait phone); stills and the
      frame stream are unaffected.
    Outcome: visual assistance for Jarvis is feasible with stills from
    camera 0. Camera stays out of xr_kit for now (Jarvis can use the
    `camera` package directly); revisit if a spatial camera API is needed.
13. Several extra panels at once (plan section 5, secondary panels). Each
    panel is keyed by a caller-chosen `id`; reusing an open id replaces
    that panel, so code written for the single-panel API behaves as
    before. Capped at 4 (`kXrMaxExperimentalPanels`): each panel is a full
    Flutter engine, and no platform limit is documented. Closing takes an
    optional id; no id closes all, as do Home Space and session close.
    Verified on the Aura 2026-12-19: the integration test opened one panel
    per edge (first 1.4 s, the next three 108-147 ms, as later engines
    share the group's compiled code), a fifth was refused with
    `unsupported`, one was closed and reopened, and Home Space closed all
    four. Hands-on, the side panel and toolbar stay open together.
14. Head pose and anchors (plan section 5). Built on ARCore for Jetpack XR
    1.0.0 (`androidx.xr.arcore:arcore`, already pulled in by SceneCore).
    The Aura defines the runtime permissions `HEAD_TRACKING` and
    `SCENE_UNDERSTANDING_COARSE` (`pm list permissions`), so xr_kit asks
    for them itself (`requestPermission`) rather than depending on a
    permission plugin; the app declares them in its manifest.
    - Head pose turns on `DeviceTrackingMode.LAST_KNOWN` on first use and
      reads `ArDevice.state`. It is polled from Dart, not streamed:
      simpler, and fast enough for the example's 4 Hz follow mode.
    - Anchors get a random id on the host and are detached when the
      session closes. With a `label`, a small native `TextView` panel is
      parented to SceneCore's `AnchorSpace.create(session, anchor)` as a
      visible marker. Persistence and Flutter panels on anchors are left
      for later.
    - Pose math (`compose`, `inverse`, yaw) lives in Dart, so it's testable
      without a device.
    The integration test needs both permissions granted first (`adb shell
    pm grant`); the example's Tracking tab requests them through the system
    prompt.
    Verified on the Aura 2026-12-19:
    - Both system prompts appear and grant. 155 head reads in about 50 s
      while turning: heading -103° to +3°, position moving up to about
      30 cm, all `tracking`.
    - Right after device tracking is turned on, the first read is
      `STOPPED` with a zero pose. An anchor placed from it landed a meter
      from where tracking started, far to the user's left. The first
      `headPose()` now waits up to 2 s for `TRACKING`, and the example
      refuses to anchor from a stale pose.
    - `ArDevice.getInstance` must come after device tracking is
      configured; calling it first made `headPose()` fail.
    - An anchor starts `paused`, then `tracking` within 2 s; it drifted
      1 mm while still. The labelled marker appears 1 m ahead and stays
      put in the room.
    - Later, markers flickered hands-on, and the system pointer ring
      flickered near them. Logging ruled out our side: the rendered
      position moved 0 mm across 20 s of 50 ms samples and tracking never
      dropped. Making the marker opaque or closing other panels did not
      help. Turning off SceneCore's scene-wide panel depth testing
      (`Scene.panelClippingConfig`, on by default) stopped it, so xr_kit
      turns it off when the first marker is shown. No public report of
      this was found.
      Depth testing matters once 3D models can pass in front of or behind
      panels, so it should become an app choice when 3D content lands.
    - The example now places anchors 1 m along the gaze (looking up puts
      it higher), with the marker kept upright; it used to keep only the
      heading, so anchors landed at eye height below the panel.
15. Hand tracking (plan section 5). ARCore `Hand.left(session)` /
    `Hand.right(session)` after `HandTrackingMode.BOTH`, behind the
    `HAND_TRACKING` permission. Joints cross the bridge as one flat list of
    7 numbers per joint in `HandJointType` order (26 joints), so a read is
    a single message; any missing joint means untracked and sends an empty
    list. Polled like head pose. Pinch is computed in Dart from the thumb
    and index tips (default threshold 2.5 cm), so it is testable without a
    device and the threshold is the app's choice. **Verified on the Aura**
    (integration test 6/6, plus hands-on): both hands start `paused` and
    switch to `tracking` within about 0.2 s of coming into view, with all
    26 joints. Seven pinches across both hands each counted once; the
    thumb-to-index gap at detection was 12–18 mm, inside the 25 mm
    threshold. With hands out of view the read is `paused` with no joints.
16. Spatial sound (plan section 5). Jetpack XR 1.0's simplest spatial
    audio path is `SpatialSoundPool.play(session, soundPool, id,
    PointSourceParams(), entity, …)`: an Android `SoundPool` sound placed
    as a point source at a SceneCore entity. xr_kit plays at the main
    panel by default or at an anchor's `AnchorSpace` (shared with the
    anchor's marker), and falls back to plain `SoundPool` stereo when the
    scene lacks `SPATIAL_AUDIO`, reporting which it did. Only short clips
    are covered; `SpatialMediaPlayer` (streams) and sound fields are left
    for later. Assets are opened by file descriptor, with a copy to the
    cache dir if the APK stores the file compressed. Sounds belong to the
    session's pool, so ids die with the session (`notFound` after). On
    the Aura (integration test): the WAV loaded in 72 ms and played as
    `spatial` at the main panel, which the Aura reports even in Home
    Space. Hands-on: a chime at the panel plays from the panel, and a loop
    at an anchor stays at its marker while walking around it. **Verified.**
17. 3D models (plan section 5). SceneCore `GltfModel.create` (asset bytes
    with the file name as key, or a file `Path`) and
    `GltfModelEntity.create(session, model, pose, parent)`. A model placed
    with `anchorId` is a child of the anchor's `AnchorSpace` and its pose
    is relative to the anchor; otherwise the perception pose is converted
    once to activity space (`perceptionSpace.transformPoseTo`) and the
    entity hangs off `ActivitySpace`, so it doesn't track recentering.
    Placing checks `SPATIAL_3D_CONTENT`, which needs Full Space; loading
    doesn't. Up to 32 placed models. Detaching an anchor removes its
    models first. Animations (`ExperimentalGltfAnimationApi`) and input on
    models are left out. The sample `example/assets/cube.glb` comes from
    `tool/make_cube.dart` (20 cm, one colour per face). Panel depth
    testing moved to the plugin and became the app's choice
    (`setPanelDepthTest`); without a choice the first marker still turns
    it off (item 14). On the Aura: the cube loaded (first load 5.3 s,
    likely the 3D renderer starting), measured 0.2 m per side, showed 1 m
    ahead and turned with `moveModel`. It looks partly see-through, as
    any content does on optical see-through glasses (dark colours add
    little light), so the sample now uses bright colours only.
    **Verified.**
18. Scene understanding (plan section 5). Planes only: ARCore
    `Plane.subscribe` after `setPlaneTracking(HORIZONTAL_AND_VERTICAL)`,
    polled like head pose. Planes merged into others (`subsumedBy`) are
    dropped; ids are kept per `Plane` object. The first call waits up to
    3 s for a surface. Putting things on a surface goes through
    `createAnchor(plane.centerPose)` rather than `Plane.createAnchor`, so
    there is one anchor path. Depth, meshes, images and QR codes are left
    for later. On the Aura: detection turned on at once and the first
    call returned a wall (2.27 x 1.09 m) and a table (0.70 x 1.48 m,
    labelled `table`); "Cube on the table" stood the cube on the real
    table. **Verified.**

    Environments: the Aura reports `APP_ENVIRONMENT` and
    `PASSTHROUGH_CONTROL` in Full Space (full set: `SPATIAL_UI`,
    `APP_ENVIRONMENT`, `PASSTHROUGH_CONTROL`, `SPATIAL_3D_CONTENT`,
    `SPATIAL_AUDIO`, `EMBED_ACTIVITY`; Home Space: `SPATIAL_AUDIO` only).
    On optical see-through glasses a skybox or passthrough change may do
    little, so they are left out until that is tried. The model loaded in
    281 ms this run, so the earlier 5.3 s was a one-off (renderer start).
19. Environment (plan section 5). Built after the Aura reported
    `APP_ENVIRONMENT` and `PASSTHROUGH_CONTROL`. `setEnvironment` reuses
    loaded glTF models as `SpatialEnvironmentPreference(null, geometry)`;
    skyboxes (`ImageBasedLightingAsset`, a zip of EXR data) are left out.
    Unloading the model in use restores the default first.
    `setPassthroughOpacity(null)` sends
    `NO_PASSTHROUGH_OPACITY_PREFERENCE`. The sample `room.glb` is an
    inward-facing box from `tool/make_cube.dart`. On the Aura: the system
    reported the environment `APP_VISIBLE` and honoured each passthrough
    request (0, 0.5, 1; `SYSTEM` again after clearing), which visibly
    dims the glasses. **Passthrough verified.** The first room (8 x 5 x
    8 m, pale, spanning 2 m below the origin) showed only as a pastel
    floor. A 5 x 3 x 5 m room with its floor at y = 0 and strong walls
    still showed only a floor, and that floor cut the app's panels in
    half: the Aura puts the environment origin near head height, not on
    the real floor. The room's floor is now 1.6 m below the origin.
    Walls have not shown in either try. **Environment geometry partly
    working on the Aura (floor only, so far).**
20. Panel memory, display type and hit testing (review of Jetpack XR 1.0,
    2026-12-20). The host keeps each experimental panel's last pose
    (relative to the main panel) when it closes, in memory only, and
    reopens the same id there unless the app passes a pose or
    `restoreLastPose: false`; apps that want positions across runs save
    `experimentalPanelPose` themselves. `displayBlendMode` reads
    `XrDevice.getPreferredDisplayBlendMode()` without needing a session.
    `hitTest` uses ARCore's `hitTest(session, Ray)`, which hits tracked
    planes, so it turns plane detection on first; SceneCore's
    `ScenePose.hitTest` (virtual content) is left for model input.
    Bridge schema version 8. **Awaiting Aura check.**
21. Model input, panels pinned to surfaces, QR codes (same review).
    Models get SceneCore's system `MovableComponent` (the system moves
    them; a move listener reports start and end) and an
    `InteractableComponent`, whose events have no tap action, so a
    press and release with the pointer turning under 5 degrees counts
    as a tap. Event poses are in the space the model was placed in, so
    they feed `moveModel` directly. Pinning uses
    `MovableComponent.createAnchorable` in place of the system movable,
    with plane detection turned on first; a pinned panel is reparented,
    so panel poses are now measured against the main panel with
    `transformPoseTo` rather than `getPose`. QR codes ask for
    `DYNAMIC` tracking and fall back to `STATIC`. Image tracking
    (`AugmentedImage`) is left until QR codes are proven on the Aura.
    Bridge schema version 9. **Awaiting Aura check.**
22. Panels that stay put. `openExperimentalPanel(parent:)` can attach a
    panel to the activity space instead of the main panel. Its start
    position is still worked out against the main panel's edge, then
    converted to activity space once. Poses (given, reported and
    remembered) are in the frame the panel was opened in; a remembered
    pose is converted with `transformPoseTo` when the same id reopens
    with the other parent. Bridge schema version 10. **Awaiting Aura
    check.**
23. Layout across restarts (for Jarvis). Perception and activity space
    origins move between runs, so poses are saved against a persisted
    anchor. `createAnchor(persist: true)` calls `Anchor.persist` (session
    configured with `AnchorPersistenceMode.LOCAL` first; persist, load and
    unpersist throw without it) and returns the anchor with its
    `persistentId` rather than a bare UUID, so it can be used straight
    away. `restoreAnchor` calls `Anchor.load` and waits (default 5 s) for
    `TRACKING`; if the room isn't recognised in time the anchor is released
    and null returned, as asked. An unknown id (`AnchorInvalidUuidException`)
    is also null. The docs name `SCENE_UNDERSTANDING_COARSE` for creating,
    loading and persisting anchors. `setMainPanelPose` is a one-off move
    (the main panel isn't reparented); side panels can be parented to the
    anchor's space and close when it is detached. Bridge schema version 11.
    On the Aura (2026-12-21, `tool/aura_anchor_persistence.sh`): saved in
    1.2 s; after a force-stop and relaunch the id was listed and the anchor
    restored tracking in 172 ms, at the same position (1.01 m from the
    head). **Persistence across an app restart verified.** Not yet tried
    across a puck reboot or in another room. A first attempt with
    `flutter test` failed: it uninstalls the app after each run, and the
    system deletes an app's saved anchors on uninstall
    (`PersistedStoragePackageUninstalledReceiver`), so the check uses a
    probe build (`example/lib/anchor_probe.dart`) instead.

24. Overlapping panels drawn in the wrong order (reported from Jarvis).
    In Full Space the compositor doesn't draw overlapping panels far to
    near: a nearer panel can be painted over by the main panel or by a
    farther panel, and the order changes as the head moves. Reproduced in
    the example (Diagnostics, "Panel draw order": two panels on an anchor
    at the main panel, 0.25 m and 0.6 m in front of it), read from the
    system UI scene graph with `tool/panel_draw_order.sh`. On the Aura
    (2026-12-21), with depth testing on: SURFACE panels wrong in every
    sample of one 6 s run (the yellow panel, 0.68–0.77 m from the head, was
    drawn before the main and side panels at about 1 m, and the user saw
    them cover it); TEXTURE panels wrong in 11 of 21 samples; turning depth
    testing off and on again while open changed nothing. SceneCore 1.0 has
    no API for draw order, so this is a **platform limit**; xr_kit can't fix
    it. Workaround for apps: don't let panels overlap. Draft issue for
    Google: `doc/android-xr-issue-panel-draw-order.md`. Found on the way:
    `createAnchor` as an app's first tracking call failed with
    `XR_ERROR_TIME_INVALID`; it now starts device tracking first.

## 6. Bugs found while building

- **Flutter 3.50 test harness:** an awaited `StreamSubscription.cancel()`
  inside `testWidgets` hangs teardown, even for a plain single-subscription
  stream. `XrKit.dispose()` no longer awaits the cancel.
- **Pigeon output is not `dart format`-stable.** Generated files are
  excluded from the format check, and Pigeon is pinned exactly so CI's
  regenerate-and-diff check is deterministic. The first GitHub CI run
  failed because the committed `messages.g.dart` had been formatted (an
  editor format-on-save); CI now runs `dart format` on the regenerated
  file before diffing, so either state passes.
