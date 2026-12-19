# camera_probe

A small Android app that checks whether an ordinary third-party app can
use the camera on an Android XR device (plan section 5, the early camera
investigation for Jarvis). It does not use xr_kit.

It lists the cameras the app can see, captures a still from one on
request, and shows a live preview that logs frame brightness. Every result
is also printed as a `PROBE` log line:

```sh
flutter build apk --debug --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb logcat -s flutter | grep PROBE
```

Revoke the permission to test recovery:

```sh
adb shell pm revoke com.mastertechsoftware.camera_probe android.permission.CAMERA
```

Results on the XREAL Aura are in `../doc/decision-record.md`, item 12.
