# xr_kit

Android XR spatial UI for Flutter apps. Check what the device can do, move
between Home Space and Full Space, and keep your normal Flutter screen
working in a spatial panel. On phones the same code runs and reports that XR
is unavailable.

> **Status: pre-release (0.1.0-dev).** The phone fallback is verified.
> Space transitions are built on Jetpack XR SceneCore 1.0.0 but have **not
> yet been verified on XR hardware**. See [Tested devices](#tested-devices).

## Platform support

| Platform | Support |
| --- | --- |
| Android XR devices (`android.software.xr.api.spatial`) | Capabilities, Home/Full Space requests, change events |
| Other Android devices | Capabilities report `isXrDevice == false`; requests fail with `XrErrorCode.unsupported` |
| iOS, web, desktop | Not supported. `capabilities()` returns `XrCapabilities.unavailable` |

Requirements: Android `minSdk` 24 or higher, `compileSdk` 36, Kotlin 2.x,
JDK 17.

## Install

```yaml
dependencies:
  xr_kit:
    path: ../xr_kit # not yet published to pub.dev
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

### Errors

Requests throw `XrException` with an `XrErrorCode`:

| Code | Meaning |
| --- | --- |
| `unsupported` | Not an XR device, or the XR session could not start |
| `permissionDenied` | The system refused the request |
| `activityDetached` | No Activity is attached to the Flutter engine |
| `sessionLost` | The XR session is not running or ended |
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
automated round-trip and lifecycle checks) and **Events** (a live log of
changes and errors). Its README lists the hardware checklist.

## Tested devices

| Device | Android | Result |
| --- | --- | --- |
| Pixel 5 | 14 | Fallback verified: capabilities, `unsupported` errors, repeated create and dispose |
| XREAL Aura (`UXP4.261012.001.O5`) | 14 | Session starts; 10 Home ↔ Full round trips with one change event each, no Activity recreation. Input, move and resize work in both spaces; state survives the round trip |

## Limitations

- One extra panel, experimental (`openExperimentalPanel`): Full Space only,
  runs in its own Flutter engine and isolate (no shared Dart objects), and
  costs roughly an engine's memory. Verified on the Aura in both render
  modes. Orbiters are not available yet.
- Poses, anchors, hand tracking, camera, spatial audio and 3D content are
  not covered.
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
| Tapping looks right but list rows do nothing in Panel Lab | Expected: the rows are only there to test scrolling |

## Development

```sh
dart run pigeon --input pigeons/messages.dart   # regenerate Dart and Kotlin together
flutter test                                    # Dart unit tests
cd example && flutter test                      # widget tests with the fake
cd example/android && ./gradlew :xr_kit:testDebugUnitTest   # Kotlin tests

# On an XR device (serial from `adb devices`):
cd example && flutter test integration_test -d <serial> --dart-define=XR_ROUND_TRIPS=10
tool/aura_lifecycle.sh <serial>                 # suspend/resume and cold starts
```

When a bridge message changes, bump `kXrKitSchemaVersion` in
`lib/src/types.dart` and `XrKitPlugin.SCHEMA_VERSION` together.
