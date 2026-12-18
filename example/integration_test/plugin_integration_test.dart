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
    show secondPanelEntrypoint, secondPanelLibrary;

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

    final home = xr.capabilityChanges
        .firstWhere((c) => c.spaceMode == XrSpaceMode.home)
        .timeout(const Duration(seconds: 15));
    await xr.requestHomeSpace();
    await home;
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
