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
    and stays closed with the switch off. Orbiters remain a later option.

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
