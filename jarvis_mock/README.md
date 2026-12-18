# jarvis_mock

Mock Jarvis card: the first consumer of xr_kit (plan section 6).

It checks that an app developer can build an XR card entirely in Dart after
the README's documented Android setup. The card has a microphone button,
streams a canned answer word by word, and can be dismissed. On the XREAL
Aura it can move between Home Space and Full Space; on a phone it is an
ordinary screen.

Everything is local and canned. There is no microphone access, network,
model, provider choice, voice activation, memory or credentials; the real
Jarvis app owns those. xr_kit has no connection to CodeFusion or AI Bridge.

## How it was set up

Only the steps in xr_kit's README:

1. `xr_kit` added as a path dependency in `pubspec.yaml`.
2. `touchscreen|navigation|colorMode` added to `android:configChanges` in
   `android/app/src/main/AndroidManifest.xml`.

No Kotlin or other native code was written.

## Run

```sh
flutter test                       # widget tests with FakeXrKitPlatform
flutter run -d <device>            # phone or Aura
```
