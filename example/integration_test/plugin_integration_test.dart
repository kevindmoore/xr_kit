// Runs against the real Android host. On a phone it checks the fallback; on
// Android XR hardware it checks that the spatial feature is detected.
//
//   cd example && flutter test integration_test -d <device-id>

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit_example/second_panel.dart'
    show secondPanelEntrypoint, secondPanelLibrary, toolbarEntrypoint;

/// Round trips in the XR test. The plan's checklist uses 10:
///   flutter test integration_test -d DEVICE_ID --dart-define=XR_ROUND_TRIPS=10
const int _roundTrips = int.fromEnvironment('XR_ROUND_TRIPS', defaultValue: 1);

/// The session opens asynchronously, so an early query can report
/// [XrSpaceMode.unknown]. Waits for the first settled snapshot.
Future<XrCapabilities> _settled(XrKit xr) async {
  final caps = await xr.capabilities();
  if (caps.spaceMode != XrSpaceMode.unknown || caps.sessionMessage != null) {
    return caps;
  }
  return xr.capabilityChanges
      .firstWhere(
        (c) => c.spaceMode != XrSpaceMode.unknown || c.sessionMessage != null,
      )
      .timeout(const Duration(seconds: 10));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capability query succeeds', (tester) async {
    final xr = XrKit();
    final caps = await xr.capabilities();

    expect(caps.sdkInt, greaterThan(0));
    expect(caps.deviceModel, isNotEmpty);
    if (caps.isXrDevice) {
      expect(caps.spatialApiVersion, greaterThan(0));
      expect(caps.spaceMode, isNot(XrSpaceMode.unavailable));
    } else {
      expect(caps.spaceMode, XrSpaceMode.unavailable);
      await expectLater(
        xr.requestFullSpace(),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.unsupported,
          ),
        ),
      );
    }
    await xr.dispose();
  });

  testWidgets('XR only: session runs and a space round trip is observed', (
    tester,
  ) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    debugPrint('XRKIT initial: $caps');
    if (!caps.isXrDevice) {
      debugPrint('XRKIT not an XR device; skipping round trip');
      await xr.dispose();
      return;
    }
    expect(caps.sessionMessage, isNull, reason: 'XR session failed to start');
    expect(caps.spaceMode, isIn([XrSpaceMode.home, XrSpaceMode.full]));

    Future<Duration> switchTo(XrSpaceMode target) async {
      final watch = Stopwatch()..start();
      final reached = xr.capabilityChanges
          .firstWhere((c) => c.spaceMode == target)
          .timeout(const Duration(seconds: 15));
      if (target == XrSpaceMode.full) {
        await xr.requestFullSpace();
      } else {
        await xr.requestHomeSpace();
      }
      final after = await reached;
      debugPrint(
        'XRKIT reached ${target.name} in ${watch.elapsedMilliseconds} ms: $after',
      );
      return watch.elapsed;
    }

    // Every mode change the host pushes, to catch duplicate or stale events.
    final modes = <XrSpaceMode>[];
    final sub = xr.capabilityChanges.listen((c) => modes.add(c.spaceMode));

    final start = caps.spaceMode;
    final other = start == XrSpaceMode.home
        ? XrSpaceMode.full
        : XrSpaceMode.home;
    for (var i = 1; i <= _roundTrips; i++) {
      debugPrint('XRKIT round trip $i/$_roundTrips');
      await switchTo(other);
      await switchTo(start);
    }
    expect((await xr.capabilities()).spaceMode, start);

    // Let any late callbacks arrive, then require exactly one event per
    // transition, alternating.
    await Future<void>.delayed(const Duration(seconds: 2));
    final expected = [
      for (var i = 0; i < _roundTrips; i++) ...[other, start],
    ];
    debugPrint('XRKIT mode events: ${modes.map((m) => m.name).join(',')}');
    expect(modes, expected);
    unawaited(sub.cancel());
    await xr.dispose();
  });

  testWidgets('XR only: experimental second panel opens and closes', (
    tester,
  ) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    if (!caps.isXrDevice) {
      await xr.dispose();
      return;
    }
    if (caps.spaceMode != XrSpaceMode.full) {
      final full = xr.capabilityChanges
          .firstWhere((c) => c.spaceMode == XrSpaceMode.full)
          .timeout(const Duration(seconds: 15));
      await xr.requestFullSpace();
      await full;
    }

    // Markers let a memory sampler running alongside line up its readings.
    for (final mode in XrPanelRenderMode.values) {
      debugPrint('XRKIT MARK ${mode.name} opening');
      final panel = await xr.openExperimentalPanel(
        entrypoint: secondPanelEntrypoint,
        libraryUri: secondPanelLibrary,
        renderMode: mode,
      );
      debugPrint('XRKIT panel: $panel');
      expect(panel.renderMode, mode);
      await Future<void>.delayed(const Duration(seconds: 8));
      debugPrint('XRKIT MARK ${mode.name} closing');
      await xr.closeExperimentalPanel();
      await Future<void>.delayed(const Duration(seconds: 5));
    }
    debugPrint('XRKIT MARK done');

    // Every edge, opened back to back: each open replaces the previous panel
    // without a close in between. The last one is the toolbar size.
    for (final placement in XrPanelPlacement.values) {
      final toolbar = placement == XrPanelPlacement.below;
      final panel = await xr.openExperimentalPanel(
        entrypoint: toolbar ? toolbarEntrypoint : secondPanelEntrypoint,
        libraryUri: secondPanelLibrary,
        placement: placement,
        widthPx: toolbar ? 640 : 720,
        heightPx: toolbar ? 160 : 900,
      );
      debugPrint('XRKIT placed: $panel');
      expect(panel.placement, placement);
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    await xr.closeExperimentalPanel();

    // One panel per edge at once, each under its own id, up to the cap.
    for (final placement in XrPanelPlacement.values) {
      final toolbar = placement == XrPanelPlacement.below;
      final panel = await xr.openExperimentalPanel(
        id: placement.name,
        entrypoint: toolbar ? toolbarEntrypoint : secondPanelEntrypoint,
        libraryUri: secondPanelLibrary,
        placement: placement,
        widthPx: toolbar ? 640 : 480,
        heightPx: toolbar ? 160 : 480,
      );
      debugPrint('XRKIT multi: $panel');
      expect(panel.id, placement.name);
    }
    expect(XrPanelPlacement.values, hasLength(kXrMaxExperimentalPanels));
    await expectLater(
      xr.openExperimentalPanel(
        id: 'extra',
        entrypoint: secondPanelEntrypoint,
        libraryUri: secondPanelLibrary,
      ),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.unsupported,
        ),
      ),
    );
    debugPrint('XRKIT MARK multi open');
    await Future<void>.delayed(const Duration(seconds: 6));
    // Close one; the others stay. Then reopen it.
    await xr.closeExperimentalPanel(id: XrPanelPlacement.left.name);
    await Future<void>.delayed(const Duration(seconds: 3));
    await xr.openExperimentalPanel(
      id: XrPanelPlacement.left.name,
      entrypoint: secondPanelEntrypoint,
      libraryUri: secondPanelLibrary,
      placement: XrPanelPlacement.left,
      widthPx: 480,
      heightPx: 480,
    );
    debugPrint('XRKIT MARK multi reopened left');
    await Future<void>.delayed(const Duration(seconds: 3));
    // Leave them open: Home Space below must close all four.

    final home = xr.capabilityChanges
        .firstWhere((c) => c.spaceMode == XrSpaceMode.home)
        .timeout(const Duration(seconds: 15));
    await xr.requestHomeSpace();
    await home;
    await xr.dispose();
  });

  // Grant both permissions before running, or this only logs and returns:
  //   adb shell pm grant com.mastertechsoftware.xr_kit_example \
  //     android.permission.HEAD_TRACKING
  //   adb shell pm grant com.mastertechsoftware.xr_kit_example \
  //     android.permission.SCENE_UNDERSTANDING_COARSE
  testWidgets('XR only: head pose and an anchor', (tester) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    final granted = [
      for (final p in XrPermission.values) await xr.hasPermission(p),
    ];
    if (!caps.isXrDevice || granted.contains(false)) {
      debugPrint(
        'XRKIT tracking skipped: XR ${caps.isXrDevice}, '
        'granted $granted',
      );
      await xr.dispose();
      return;
    }

    // Tracking can take a moment to start after device tracking turns on.
    XrTrackedPose head = await xr.headPose();
    for (
      var i = 0;
      i < 20 && head.trackingState != XrTrackingState.tracking;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      head = await xr.headPose();
    }
    debugPrint('XRKIT head: $head');
    expect(head.trackingState, XrTrackingState.tracking);
    final q = head.pose.orientation;
    expect(
      q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w,
      closeTo(1, 1e-3),
      reason: 'orientation is a unit quaternion',
    );

    final target = head.pose.compose(const XrPose(XrVector3(0, 0, -1)));
    final anchor = await xr.createAnchor(target);
    debugPrint('XRKIT anchor: $anchor');
    expect(anchor.pose.position.distanceTo(target.position), lessThan(0.05));

    await Future<void>.delayed(const Duration(seconds: 2));
    final later = await xr.anchor(anchor.id);
    debugPrint('XRKIT anchor after 2 s: $later');
    expect(later, isNotNull);
    expect(
      later!.pose.position.distanceTo(anchor.pose.position),
      lessThan(0.10),
      reason: 'a still anchor should barely move',
    );

    await xr.detachAnchor(id: anchor.id);
    expect(await xr.anchor(anchor.id), isNull);
    await xr.dispose();
  });

  // Needs HAND_TRACKING granted (adb shell pm grant … HAND_TRACKING).
  // Hands may be out of view, so this checks the call works and the
  // shape of the result, not that a hand is seen.
  testWidgets('XR only: both hands can be read', (tester) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    if (!caps.isXrDevice ||
        !await xr.hasPermission(XrPermission.handTracking)) {
      debugPrint('XRKIT hands skipped');
      await xr.dispose();
      return;
    }
    for (var i = 0; i < 8; i++) {
      for (final side in XrHandSide.values) {
        final hand = await xr.hand(side);
        expect(hand.side, side);
        expect(
          hand.joints.length,
          hand.isTracked ? XrHandJoint.values.length : 0,
        );
        if (i % 4 == 0) debugPrint('XRKIT hand: $hand');
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    await xr.dispose();
  });

  // Plays the sample chime at the main panel, then at an anchor ahead
  // (when anchors are allowed). Listen for both on the glasses.
  testWidgets('XR only: chime at the panel and at an anchor', (tester) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    if (!caps.isXrDevice) {
      await xr.dispose();
      return;
    }
    await expectLater(
      xr.loadSound(asset: 'assets/missing.wav'),
      throwsA(
        isA<XrException>().having((e) => e.code, 'code', XrErrorCode.notFound),
      ),
    );
    final watch = Stopwatch()..start();
    final chime = await xr.loadSound(asset: 'assets/chime.wav');
    debugPrint('XRKIT sound loaded in ${watch.elapsedMilliseconds} ms: $chime');

    final atPanel = await xr.playSound(chime, volume: 0.6);
    debugPrint('XRKIT sound: $atPanel');
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    if (await xr.hasPermission(XrPermission.sceneUnderstanding) &&
        await xr.hasPermission(XrPermission.headTracking)) {
      final head = await xr.headPose();
      final anchor = await xr.createAnchor(
        head.pose.compose(const XrPose(XrVector3(0, 0, -1))),
      );
      final looping = await xr.playSound(
        chime,
        anchorId: anchor.id,
        volume: 0.6,
        loop: true,
      );
      debugPrint('XRKIT sound: $looping');
      expect(looping.anchorId, anchor.id);
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      // Detaching the anchor stops the loop.
      await xr.detachAnchor(id: anchor.id);
      await expectLater(
        xr.playSound(chime, anchorId: anchor.id),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.notFound,
          ),
        ),
      );
    } else {
      debugPrint('XRKIT sound at anchor skipped (no permission)');
    }
    await xr.unloadSound();
    await expectLater(
      xr.playSound(chime),
      throwsA(
        isA<XrException>().having((e) => e.code, 'code', XrErrorCode.notFound),
      ),
    );
    await xr.dispose();
  });

  // Turns on plane detection and logs what it finds. Look at the floor or
  // a table while it runs.
  testWidgets('XR only: planes', (tester) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    if (!caps.isXrDevice ||
        !await xr.hasPermission(XrPermission.sceneUnderstanding)) {
      debugPrint('XRKIT planes skipped (not XR, or no permission)');
      await xr.dispose();
      return;
    }
    final watch = Stopwatch()..start();
    final first = await xr.planes();
    debugPrint(
      'XRKIT planes: ${first.length} after ${watch.elapsedMilliseconds} ms',
    );
    await Future<void>.delayed(const Duration(seconds: 3));
    final later = await xr.planes();
    for (final p in later) {
      debugPrint('XRKIT plane: $p');
      expect(p.width, greaterThanOrEqualTo(0));
      expect(p.depth, greaterThanOrEqualTo(0));
    }
    // Ids stay the same for the same surface.
    final ids = first.map((p) => p.id).toSet();
    debugPrint(
      'XRKIT planes kept ${later.where((p) => ids.contains(p.id)).length} '
      'of ${ids.length} ids',
    );
    await xr.dispose();
  });

  // Loads the sample cube. Placing it needs Full Space, so outside Full
  // Space this checks that placing fails cleanly instead.
  testWidgets('XR only: load and place the cube', (tester) async {
    final xr = XrKit();
    final caps = await _settled(xr);
    if (!caps.isXrDevice) {
      await xr.dispose();
      return;
    }
    final notFound = throwsA(
      isA<XrException>().having((e) => e.code, 'code', XrErrorCode.notFound),
    );
    await expectLater(xr.loadModel(asset: 'assets/missing.glb'), notFound);
    final watch = Stopwatch()..start();
    final cube = await xr.loadModel(asset: 'assets/cube.glb');
    debugPrint('XRKIT model loaded in ${watch.elapsedMilliseconds} ms: $cube');

    const ahead = XrPose(XrVector3(0, 1.4, -1.2));
    if (caps.spaceMode == XrSpaceMode.full) {
      final placed = await xr.placeModel(cube, ahead);
      debugPrint('XRKIT model placed: $placed size ${placed.size}');
      expect(placed.size.x, closeTo(0.2, 0.01));
      await xr.moveModel(placed, ahead, scale: 2);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await xr.removeModel(placed);
      await expectLater(xr.moveModel(placed, ahead), notFound);
    } else {
      await expectLater(
        xr.placeModel(cube, ahead),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.unsupported,
          ),
        ),
      );
    }
    await xr.unloadModel();
    await expectLater(xr.placeModel(cube, ahead), notFound);
    await xr.dispose();
  });

  testWidgets('repeated create and dispose is safe', (tester) async {
    for (var i = 0; i < 10; i++) {
      final xr = XrKit();
      final sub = xr.capabilityChanges.listen((_) {});
      await xr.capabilities();
      unawaited(sub.cancel());
      await xr.dispose();
      await xr.dispose();
    }
  });
}
