# xr_kit example

The example app and the hardware test app for xr_kit. It runs on any Android
device: on a phone it shows the fallback, and on Android XR hardware it
switches spaces.

```sh
cd example
flutter run -d <device-id>
```

## Where each feature is shown

| xr_kit feature | Where |
| --- | --- |
| `XrKit.capabilities()` | Diagnostics, all fields; **Query again** or pull to refresh |
| `XrCapabilities.isXrDevice`, spatial and OpenXR features | Diagnostics → Device |
| `activityAttached`, `spaceMode`, `sessionMessage` | Diagnostics → Current state |
| `canRequestFullSpace`, `canRequestHomeSpace` | Diagnostics → Allowed now; Panel Lab toggle label |
| `requestFullSpace()` / `requestHomeSpace()` | Panel Lab toggle; Diagnostics buttons (sent even when not allowed) |
| `capabilityChanges` stream | Events tab (field-by-field diff); Panel Lab mode and transition count |
| `XrException` and `XrErrorCode` | Red error text in Panel Lab and Diagnostics; error entries in Events |
| Repeated create and `dispose()` | Diagnostics → **Controller lifecycle** |
| `FakeXrKitPlatform` | `test/widget_test.dart` |

## Hardware checklist (plan section 2)

Run on the Aura with the puck connected over USB. Record the results in the
decision record.

1. **Panel Lab, Home Space:** type "Aura", tap **+1** until the count is 7,
   and scroll the list halfway.
2. **Enter Full Space.** Check that the mode reads *Full Space* and the
   Events tab shows `mode home → full`.
3. **Move and resize the panel** with the system controls. Tap **+1** with
   hand input, then with the puck. The count must be 9. Edit the text field
   and check that hit targets still line up after resizing.
4. **Return to Home Space.** The text, count and scroll position must be
   unchanged.
5. **Diagnostics → 10 space round trips.** Expect `10/10 passed`. Then
   suspend and resume the app, reopen the keyboard, and relaunch. Watch
   Events and `adb logcat -s XrKit` for stale or duplicate changes.
6. **Diagnostics → Controller lifecycle.** Expect the pass message.

A relaunch starts a fresh process, so Panel Lab state resets. That is
expected.

## Tests

```sh
flutter test                                   # widget tests with the fake
flutter test integration_test -d <device-id>   # real host on a device
```
