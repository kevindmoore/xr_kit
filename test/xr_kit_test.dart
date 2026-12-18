import 'package:flutter_test/flutter_test.dart';
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit/xr_kit_pigeon.dart';
import 'package:xr_kit/xr_kit_platform_interface.dart';

void main() {
  test('PigeonXrKit is the default platform', () {
    expect(XrKitPlatform.instance, isA<PigeonXrKit>());
  });

  group('XrKit on a phone', () {
    late FakeXrKitPlatform fake;
    late XrKit xr;

    setUp(() {
      fake = FakeXrKitPlatform();
      xr = XrKit(platform: fake);
    });

    tearDown(() => xr.dispose());

    test('reports a usable fallback', () async {
      final caps = await xr.capabilities();
      expect(caps.isXrDevice, isFalse);
      expect(caps.spaceMode, XrSpaceMode.unavailable);
      expect(caps.canRequestFullSpace, isFalse);
    });

    test('Full Space request fails as unsupported', () async {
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
    });
  });

  group('XrKit on a headset', () {
    late FakeXrKitPlatform fake;
    late XrKit xr;

    setUp(() {
      fake = FakeXrKitPlatform.headset();
      xr = XrKit(platform: fake);
    });

    tearDown(() => xr.dispose());

    test('space requests change mode and notify listeners', () async {
      final modes = <XrSpaceMode>[];
      final sub = xr.capabilityChanges.listen((c) => modes.add(c.spaceMode));

      await xr.requestFullSpace();
      await xr.requestHomeSpace();
      await Future<void>.delayed(Duration.zero);

      expect(modes, [XrSpaceMode.full, XrSpaceMode.home]);
      expect(fake.requests, ['full', 'home']);
      await sub.cancel();
    });

    test('detached Activity yields activityDetached', () async {
      fake.emit(fake.current.copyWith(activityAttached: false));
      await expectLater(
        xr.requestFullSpace(),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.activityDetached,
          ),
        ),
      );
    });

    test('scripted host errors surface as typed exceptions', () async {
      fake.nextError = const XrException(XrErrorCode.sessionLost);
      await expectLater(
        xr.requestFullSpace(),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.sessionLost,
          ),
        ),
      );
      // The error is consumed; the next request succeeds.
      await xr.requestFullSpace();
      expect(fake.current.spaceMode, XrSpaceMode.full);
    });

    test('experimental panel needs Full Space', () async {
      await expectLater(
        xr.openExperimentalPanel(entrypoint: 'secondPanel'),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.unsupported,
          ),
        ),
      );

      await xr.requestFullSpace();
      final panel = await xr.openExperimentalPanel(entrypoint: 'secondPanel');
      expect(panel.renderMode, XrPanelRenderMode.surface);
      expect(fake.experimentalEntrypoint, 'secondPanel');
      expect(fake.experimentalPanel, isNotNull);
    });

    test('Home Space closes the experimental panel', () async {
      await xr.requestFullSpace();
      await xr.openExperimentalPanel(entrypoint: 'secondPanel');
      await xr.requestHomeSpace();
      expect(fake.experimentalPanel, isNull);
    });
  });

  group('lifecycle', () {
    test('dispose is idempotent and closes the change stream', () async {
      final xr = XrKit(platform: FakeXrKitPlatform.headset());
      final done = xr.capabilityChanges.drain<void>();

      await xr.dispose();
      await xr.dispose();

      await done;
      expect(xr.isDisposed, isTrue);
      expect(xr.capabilities, throwsStateError);
    });

    test('several controllers share one platform independently', () async {
      final fake = FakeXrKitPlatform.headset();
      final a = XrKit(platform: fake);
      final b = XrKit(platform: fake);
      final seenByB = <XrSpaceMode>[];
      b.capabilityChanges.listen((c) => seenByB.add(c.spaceMode));
      a.capabilityChanges.listen((_) {});

      await a.dispose();
      await b.requestFullSpace();
      await Future<void>.delayed(Duration.zero);

      expect(seenByB, [XrSpaceMode.full]);
      await b.dispose();
    });
  });

  test('XrCapabilities compares by value', () {
    const a = FakeXrKitPlatform.headsetCapabilities;
    expect(a.copyWith(), a);
    expect(a.copyWith().hashCode, a.hashCode);
    expect(a.copyWith(activityAttached: false), isNot(a));
  });
}
