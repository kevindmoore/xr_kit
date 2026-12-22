# xr_kit

Android XR spatial UI for Flutter apps. Check what the device can do, move
between Home Space and Full Space, and keep your normal Flutter screen
working in a spatial panel. On phones the same code runs and reports that XR
is unavailable.

> **Status: pre-release (0.1.0-dev).** Built on Jetpack XR 1.0.0 and
> tested on the XREAL Aura (Android XR). Space transitions, extra panels,
> head and hand tracking, anchors (including saving them across restarts),
> surfaces, spatial sound and 3D models are verified there; features
> marked *experimental* may still change. See [Tested devices](#tested-devices)
> and [`doc/feature-matrix.md`](doc/feature-matrix.md).

## Platform support

| Platform | Support |
| --- | --- |
| Android XR devices (`android.software.xr.api.spatial`) | Capabilities, Home/Full Space, extra panels, tracking, anchors, surfaces, sound, 3D models |
| Other Android devices | Capabilities report `isXrDevice == false`; requests fail with `XrErrorCode.unsupported` |
| iOS, web, desktop | Not supported. `capabilities()` returns `XrCapabilities.unavailable` |

Requirements: Flutter 3.50.1 or newer (Dart 3.14), Android `minSdk` 24 or
higher, `compileSdk` 36, Kotlin 2.x, JDK 17.

## Install

```yaml
dependencies:
  xr_kit: ^0.1.0-dev.1
```

xr_kit isn't on pub.dev yet. Until it is, depend on the GitHub repo:

```yaml
dependencies:
  xr_kit:
    git:
      url: https://github.com/kevindmoore/xr_kit.git
      ref: main
```

The plugin's manifest declares `android.software.xr.api.spatial` as optional
(`required="false"`), so the app still installs on phones.

**One manifest change is required.** Add `touchscreen|navigation|colorMode`
to the `android:configChanges` of your `MainActivity` in
`android/app/src/main/AndroidManifest.xml`:

```xml
android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode|touchscreen|navigation|colorMode"
```

On the XREAL Aura, entering Full Space (and putting the glasses on or
taking them off) changes the `touchscreen` configuration. Flutter's
template doesn't handle it, so Android recreates the Activity, which
destroys the Flutter engine and resets all Dart state.

Optional: to launch straight into Full Space on XR devices, add this inside
your `<activity>` in `android/app/src/main/AndroidManifest.xml`:

```xml
<property
    android:name="android.window.PROPERTY_XR_ACTIVITY_START_MODE"
    android:value="XR_ACTIVITY_START_MODE_FULL_SPACE_MANAGED" />
```

Without it, apps start in Home Space.

## Usage

```dart
import 'package:xr_kit/xr_kit.dart';

final xr = XrKit();

final caps = await xr.capabilities();
if (caps.canRequestFullSpace) {
  await xr.requestFullSpace(); // returns once requested
}

// The actual mode change arrives here. Enable spatial controls from this.
final sub = xr.capabilityChanges.listen((caps) {
  print('Now in ${caps.spaceMode.name}');
});

// Later
await sub.cancel();
await xr.dispose(); // safe to call more than once
```

### Capabilities

`XrCapabilities` is an immutable snapshot. It keeps three things separate:

- **Hardware:** `isXrDevice`, `spatialApiSupported` / `spatialApiVersion`,
  `openXrSupported` / `openXrVersion`.
- **Current state:** `spaceMode` (`unavailable`, `unknown`, `home`,
  `full`), `activityAttached`, and `sessionMessage` (why the XR session
  isn't running, if it isn't). The session starts asynchronously, so a
  query right at launch can return `unknown` with no `sessionMessage`;
  listen to `capabilityChanges` for the settled value.
- **Allowed now:** `canRequestFullSpace`, `canRequestHomeSpace`.

### Head pose and anchors (experimental)

Verified on the XREAL Aura. Declare the permissions your app uses in
`AndroidManifest.xml`, then request them at runtime:

```xml
<uses-permission android:name="android.permission.HEAD_TRACKING" />
<uses-permission android:name="android.permission.SCENE_UNDERSTANDING_COARSE" />
```

```dart
if (!await xr.requestPermission(XrPermission.headTracking)) return;
final head = await xr.headPose(); // poll for updates
print('${head.trackingState.name} at ${head.pose.position}');

// A point one meter in front of the head, as an anchor.
if (!await xr.requestPermission(XrPermission.sceneUnderstanding)) return;
final ahead = head.pose.compose(const XrPose(XrVector3(0, 0, -1)));
final anchor = await xr.createAnchor(ahead, label: 'Here'); // label shows a marker
final latest = await xr.anchor(anchor.id); // null once detached
await xr.detachAnchor(id: anchor.id);
```

Hands (needs `android.permission.HAND_TRACKING` in the manifest too):

```dart
if (await xr.requestPermission(XrPermission.handTracking)) {
  final right = await xr.hand(XrHandSide.right); // poll for updates
  if (right.isTracked) {
    print('index tip at ${right.joints[XrHandJoint.indexTip]!.position}');
    if (right.isPinching()) print('pinch');
  }
}
```

Poses are in perception space: meters, +y up, -z forward, from wherever
tracking started. `XrPose` has `compose`, `inverse`, `transformPoint` and
`forward`; `XrQuaternion` has `rotate` and `yawDegrees`. Anchors last until
detached or the XR session ends, unless saved with `persist: true` (see
[Keeping a layout across restarts](#keeping-a-layout-across-restarts-experimental)).

### Extra panels (experimental)

A second Flutter UI in its own spatial panel, in Full Space. Each panel runs
its own engine from a top-level entrypoint, so it shares no Dart objects with
the main app; pass data through your own storage or platform channels.

```dart
@pragma('vm:entry-point')
void toolbarMain() => runApp(const ToolbarApp());

final panel = await xr.openExperimentalPanel(
  id: 'toolbar',
  entrypoint: 'toolbarMain',
  libraryUri: 'package:my_app/toolbar.dart',
  placement: XrPanelPlacement.below, // or left, right, above
  widthPx: 640,
  heightPx: 160,
);
await xr.closeExperimentalPanel(id: 'toolbar');
```

- Up to 4 at once, each keyed by `id`. `renderMode` is `surface` (default)
  or `texture`.
- The user can move a panel by its system bar. Reopening the same `id`
  puts it back where it was left (`restoreLastPose`); read the position
  with `experimentalPanelPose` and clear it with
  `forgetExperimentalPanelPose`. Or pass an explicit `pose`.
- `parent` sets what the panel moves with: `mainPanel` (default, follows
  the main panel), `activitySpace` (stays put when the main panel moves) or
  `anchor` with `anchorId` (fixed in the room; closes when the anchor is
  detached).
- `pinToSurfaces: true` lets the user stick a panel to a wall or table.
- Don't let panels overlap: the system may draw them in the wrong order
  (see [Limitations](#limitations)).

### Surfaces (experimental)

Floors, walls, tables and ceilings the device has detected. Needs
`XrPermission.sceneUnderstanding`. The first call turns detection on;
look around the room and poll for more.

```dart
final planes = await xr.planes();
final table = planes.where((p) => p.label == XrPlaneLabel.table).firstOrNull;
if (table != null) {
  // centerPose's +y is the surface normal.
  final anchor = await xr.createAnchor(table.centerPose);
  await xr.placeModel(cube, const XrPose(XrVector3(0, 0.1, 0)), anchorId: anchor.id);
}
```

Each `XrPlane` has a `type` (`horizontalUp`, `horizontalDown`,
`vertical`), a `label`, `width` and `depth` along its center pose's x and
z, and its outline `polygon`. Ids stay the same while a surface is
tracked.

To find the surface the user is looking at, cast a ray from the head:

```dart
final head = await xr.headPose();
final hits = await xr.hitTest(head.pose.position, head.pose.forward);
if (hits.isNotEmpty) {
  final anchor = await xr.createAnchor(hits.first.pose); // +y is the normal
}
```

### QR codes (experimental)

`qrCodes()` returns the codes in view, with their decoded `data` and a
`centerPose` (+y out of the code) to anchor content on. Needs
`XrPermission.sceneUnderstanding`; poll while the user looks at a code.

### Grabbing and tapping models (experimental)

```dart
final cube = await xr.placeModel(model, pose);
await xr.setModelInteraction(cube); // movable and tappable
xr.modelEvents.listen((e) {
  if (e.kind == XrModelEventKind.tap) { /* e.pose is where it is now */ }
});
```

Panels can stick to surfaces too: `openExperimentalPanel(...,
pinToSurfaces: true)`.

### Keeping a layout across restarts (experimental)

Activity-space and perception-space poses don't survive a restart (the
origin moves), so save the layout against a persisted anchor:

```dart
// Save: one anchor near the panels, poses relative to it.
final anchor = await xr.createAnchor(pose, persist: true);
final mainRel = await xr.mainPanelPose(anchorId: anchor.id);
// Store anchor.persistentId and mainRel yourself (e.g. shared_preferences).

// After a restart:
final back = await xr.restoreAnchor(savedId); // null: room not recognised
if (back != null) {
  await xr.setMainPanelPose(mainRel, anchorId: back.id);
  await xr.openExperimentalPanel(entrypoint: 'side',
      parent: XrPanelParent.anchor, anchorId: back.id, pose: sideRel);
}
```

Needs `XrPermission.sceneUnderstanding`. `tool/aura_anchor_persistence.sh`
checks save, kill and restore on the glasses.

### Display type

`displayBlendMode()` tells see-through glasses
(`XrDisplayBlendMode.additive`, such as the XREAL Aura) from opaque
headsets (`alphaBlend`). On additive displays black is transparent and
dark colours look faint, so use bright content there.

### Spatial sound (experimental)

Short sounds (a few seconds of WAV, OGG or MP3) placed in space. List the
file under `flutter: assets:` in `pubspec.yaml`, or pass a file `path:`.

```dart
final chime = await xr.loadSound(asset: 'assets/chime.wav');
await xr.playSound(chime); // from the main panel
final loop = await xr.playSound(chime, anchorId: anchor.id, loop: true);
await xr.stopSound(loop); // detaching the anchor also stops it
```

When the system has no spatial audio the sound plays as plain stereo and
`XrSoundStream.spatial` is false. Sounds don't outlive the XR session;
after a `notFound` error, load them again.

### 3D models (experimental)

glTF 2.0 models (`.glb`, or a self-contained `.gltf`), from an asset or a
file `path:`. Load once, place as many copies as you like. Placing needs
Full Space.

```dart
final cube = await xr.loadModel(asset: 'assets/cube.glb');
// Relative to an anchor: follows it, and goes when it is detached.
final pinned = await xr.placeModel(cube, XrPose.identity, anchorId: anchor.id);
// Or at a perception-space pose, fixed in the room when placed.
final free = await xr.placeModel(cube, pose, scale: 0.5);
await xr.moveModel(free, newPose, scale: 0.5);
await xr.removeModel(free);   // or removeModel() for all
await xr.unloadModel(cube);   // also removes its copies
```

`XrModelInstance.size` is the model's bounding box in meters before
scaling. Animations are not exposed yet (SceneCore marks them
experimental).

An environment surrounds the user with a loaded model (large, facing
inward), and passthrough can be turned down or up. Both need Full Space,
and the system has the final say:

```dart
final room = await xr.loadModel(asset: 'assets/room.glb');
await xr.setEnvironment(room);       // null restores the default
await xr.setPassthroughOpacity(0.5); // null drops the preference
final now = await xr.passthroughOpacity();
```

Panel depth testing decides whether panels and 3D content hide each other
by distance. It doesn't change the order panels are drawn in relative to
each other. xr_kit turns it off when the first anchor marker shows,
because markers flicker with it on (seen on the XREAL Aura). Call
`xr.setPanelDepthTest(true)` to keep it on, for example when models should
pass behind panels; after that, markers leave your choice alone.

### Errors

Requests throw `XrException` with an `XrErrorCode`:

| Code | Meaning |
| --- | --- |
| `unsupported` | Not an XR device, or the XR session could not start |
| `permissionDenied` | The system refused the request |
| `activityDetached` | No Activity is attached to the Flutter engine |
| `sessionLost` | The XR session is not running or ended |
| `notFound` | The sound, model, anchor, asset or file doesn't exist (or is from an earlier session) |
| `schemaMismatch` | Dart and native halves of xr_kit are out of sync; rebuild the app |
| `unknown` | Any other native failure; see `message` |

### Testing your app

Use the in-memory fake, so tests need no device:

```dart
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';

final fake = FakeXrKitPlatform.headset(); // or FakeXrKitPlatform() for a phone
final xr = XrKit(platform: fake);

await xr.requestFullSpace();
expect(fake.current.spaceMode, XrSpaceMode.full);

fake.nextError = const XrException(XrErrorCode.sessionLost); // script failures
fake.emit(fake.current.copyWith(activityAttached: false));   // simulate the host
```

Note for widget tests on Flutter 3.50: don't `await` a
`StreamSubscription.cancel()` inside `testWidgets`; it hangs test teardown.
`XrKit.dispose()` already avoids this.

## How it works

The plugin holds one Jetpack XR `Session` per attached Activity and rebuilds
it after configuration changes. Your Flutter UI keeps rendering in the
Activity's own window, which is the main panel in Full Space, so widget state
survives transitions. The current mode comes from the `SPATIAL_UI` spatial
capability, which is present only in Full Space. Because the system shows no
window controls in Full Space, the plugin adds move and resize handles to the
main panel itself. Rendering stays native; only
small snapshots cross the Pigeon bridge.

## Example

[`example/`](example/) contains **Panel Lab** (state, input and scroll checks
across transitions), **Diagnostics** (every capability field, both requests,
extra panels and the panel draw-order repro, automated round-trip and
lifecycle checks), **Tracking** (permissions, head and hands, anchors and
saved anchors, surfaces and hit tests, QR codes, sound, 3D models,
environment and passthrough) and **Events** (a live log of changes and
errors). Its README lists the hardware checklist.

`tool/run_example.sh` runs it on the glasses (USB first, then Wi-Fi).

## Tested devices

| Device | Android | Result |
| --- | --- | --- |
| Pixel 5 | 14 | Fallback verified: capabilities, `unsupported` errors, repeated create and dispose |
| XREAL Aura (`UXP4.261012.001.O5`) | 14 | Session starts; 10 Home ↔ Full round trips with one change event each, no Activity recreation. Input, move and resize work in both spaces; state survives the round trip. Extra panels (both render modes), head and hand tracking, anchors, anchors saved across an app restart, surfaces, spatial sound and 3D models work. Overlapping panels can draw in the wrong order (see Limitations) |

## Limitations

- Extra panels, experimental (`openExperimentalPanel`): up to
  `kXrMaxExperimentalPanels` (4) at once, each keyed by an `id`. Full Space
  only; each runs in its own Flutter engine and isolate (no shared Dart
  objects) and costs roughly an engine's memory. Verified on the Aura in both render
  modes. It can sit against any edge of the main panel (`placement`) at a
  chosen size, so a short panel `below` works as an orbiter-style toolbar;
  Compose for XR's own `Orbiter` is not available.
- Head pose and anchors are polled, not streamed. Saved anchors are
  verified across an app restart, not yet across a device reboot; they
  are deleted when the app is uninstalled. What can be attached to an
  anchor is the text marker from `createAnchor(label:)`, sounds
  (`playSound(anchorId:)`), 3D models (`placeModel(anchorId:)`) and extra
  panels (`openExperimentalPanel(parent: XrPanelParent.anchor)`).
- Hands are polled like head pose; there are no gesture events beyond
  `isPinching`. Sound is limited to short clips (`SoundPool`); streamed
  audio, sound fields and camera are not covered. 3D models can be grabbed
  and tapped but not animated. Environments take a glTF model only;
  skyboxes and image-based lighting are not covered. See [`doc/feature-matrix.md`](doc/feature-matrix.md) for
  the status of each feature.
- Overlapping panels can be drawn in the wrong order in Full Space: a
  nearer panel may be covered by the main panel or a farther one, changing
  as the head moves. This is the Android XR compositor (seen on the XREAL
  Aura with SceneCore 1.0); panel type and depth testing don't change it,
  and there is no API to set the order. Lay panels out so they don't
  overlap. See [`doc/android-xr-issue-panel-draw-order.md`](doc/android-xr-issue-panel-draw-order.md).
- The Activity is assumed to be the default `FlutterActivity` with one
  engine.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| `spaceMode` is `unknown` on an XR device | Right at launch this is normal while the session starts; wait for a capability change. If it stays, read `sessionMessage`; the XR runtime APK may be missing or outdated |
| `schemaMismatch` | Do a full rebuild (`flutter clean`), not a hot restart, after updating xr_kit |
| Mode change never arrives | Check `adb logcat -s XrKit` and the example's Events tab |
| App state resets when entering Full Space or putting the glasses on | The Activity is being recreated. Add `touchscreen\|navigation\|colorMode` to `android:configChanges` (see Install). `adb logcat -b events \| grep wm_relaunch` confirms it |
| Panel can't be moved or resized in Full Space | Android XR draws no window controls there; xr_kit adds its own. Look for `Panel controls added: 2 of 2` in `adb logcat -s XrKit` |
| Release build fails in R8 with `Missing class com.android.extensions.xr...` | Those classes ship on the device. xr_kit's consumer rules cover them; if you use your own `proguard-rules.pro` without consumer rules, add `-dontwarn com.android.extensions.xr.**` |
| `adb install` drops the device partway (Aura puck over USB) | Small commands work but large transfers cut out. Install arm64 only (`--target-platform android-arm64`), try another cable or port, or use Wi-Fi debugging: `adb tcpip 5555`, then `adb connect <puck-ip>:5555` |
| Wireless debugging is on but `adb connect` fails | Its port is random, not 5555: find it with `adb mdns services` (`_adb-tls-connect`). If `adb` says "No route to host" while ping works, restart it (`adb kill-server; adb start-server`) so macOS grants it local network access. `tool/run_example.sh` does the lookup |
| Log flooded with `D/XrExtensions` lines | That's the system XR library, not xr_kit. `tool/quiet_xr_logs.sh` hides its debug lines until the puck restarts (`--undo` restores them) |
| Saved anchors are gone | `flutter test integration_test` uninstalls the app after each run, and Android XR deletes an app's saved anchors on uninstall. Test persistence with an installed build (`tool/aura_anchor_persistence.sh`) |
| A panel is covered by a farther one | Android XR compositor limit (see Limitations). `tool/panel_draw_order.sh` prints the draw order and head position |
| Tapping looks right but list rows do nothing in Panel Lab | Expected: the rows are only there to test scrolling |

## Development

```sh
dart run pigeon --input pigeons/messages.dart && dart format lib/src/messages.g.dart   # regenerate Dart and Kotlin together
flutter test                                    # Dart unit tests
cd example && flutter test                      # widget tests with the fake
cd example/android && ./gradlew :xr_kit:testDebugUnitTest   # Kotlin tests

# On an XR device (serial from `adb devices`):
cd example && flutter test integration_test -d <serial> --dart-define=XR_ROUND_TRIPS=10
tool/aura_lifecycle.sh <serial>                 # suspend/resume and cold starts
tool/aura_anchor_persistence.sh                 # save, kill, relaunch, restore an anchor
tool/run_example.sh                             # run the example on the glasses
tool/quiet_xr_logs.sh                           # hide XrExtensions debug logging
tool/panel_draw_order.sh [package]              # live panel draw order and depth-test state
```

When a bridge message changes, bump `kXrKitSchemaVersion` in
`lib/src/types.dart` and `XrKitPlugin.SCHEMA_VERSION` together.
