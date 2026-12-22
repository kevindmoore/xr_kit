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
      expect(panel.placement, XrPanelPlacement.right);
      expect((panel.widthPx, panel.heightPx), (720, 900));
      expect(fake.experimentalEntrypoint, 'secondPanel');
      expect(fake.experimentalPanel, isNotNull);
    });

    test('a reopened panel goes back where it was when it closed', () async {
      await xr.requestFullSpace();
      const moved = XrPose(XrVector3(0.8, 0.2, 0.1));
      expect(await xr.experimentalPanelPose('today'), isNull);
      await xr.openExperimentalPanel(id: 'today', entrypoint: 'secondPanel');
      fake.panelPoses['today'] = moved; // The user drags it.
      await xr.closeExperimentalPanel(id: 'today');
      expect(await xr.experimentalPanelPose('today'), moved);

      await xr.openExperimentalPanel(id: 'today', entrypoint: 'secondPanel');
      expect(fake.panelPoses['today'], moved);

      await xr.closeExperimentalPanel();
      await xr.openExperimentalPanel(
        id: 'today',
        entrypoint: 'secondPanel',
        restoreLastPose: false,
      );
      expect(fake.panelPoses['today'], isNull);

      await xr.closeExperimentalPanel(id: 'today');
      await xr.forgetExperimentalPanelPose(id: 'today');
      expect(await xr.experimentalPanelPose('today'), isNull);
      await xr.openExperimentalPanel(id: 'today', entrypoint: 'secondPanel');
      expect(fake.panelPoses['today'], isNull);
    });

    test('a panel can stay put in activity space', () async {
      await xr.requestFullSpace();
      final follows = await xr.openExperimentalPanel(entrypoint: 'p');
      expect(follows.parent, XrPanelParent.mainPanel);
      final fixed = await xr.openExperimentalPanel(
        id: 'fixed',
        entrypoint: 'p',
        parent: XrPanelParent.activitySpace,
      );
      expect(fixed.parent, XrPanelParent.activitySpace);
      expect(
        fake.experimentalPanels['fixed']!.parent,
        XrPanelParent.activitySpace,
      );
      expect(fixed.toString(), contains('in activitySpace'));
    });

    test('pinning a panel to surfaces needs scene understanding', () async {
      await xr.requestFullSpace();
      await expectLater(
        xr.openExperimentalPanel(
          entrypoint: 'secondPanel',
          pinToSurfaces: true,
        ),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.permissionDenied,
          ),
        ),
      );
      fake.grantedPermissions.add(XrPermission.sceneUnderstanding);
      await xr.openExperimentalPanel(
        entrypoint: 'secondPanel',
        pinToSurfaces: true,
      );
      expect(fake.pinnedPanels, {kXrDefaultPanelId});
    });

    test('experimental panel size is range-checked before the host', () async {
      await xr.requestFullSpace();
      fake.requests.clear();
      expect(
        () => xr.openExperimentalPanel(entrypoint: 'p', heightPx: 10),
        throwsRangeError,
      );
      expect(
        () => xr.openExperimentalPanel(entrypoint: 'p', widthPx: 5000),
        throwsRangeError,
      );
      expect(fake.requests, isEmpty);

      final bar = await xr.openExperimentalPanel(
        entrypoint: 'toolbar',
        placement: XrPanelPlacement.below,
        widthPx: 640,
        heightPx: 160,
      );
      expect(bar.placement, XrPanelPlacement.below);
      expect((bar.widthPx, bar.heightPx), (640, 160));
    });

    test('Home Space closes every experimental panel', () async {
      await xr.requestFullSpace();
      await xr.openExperimentalPanel(entrypoint: 'secondPanel');
      await xr.openExperimentalPanel(id: 'bar', entrypoint: 'toolbar');
      await xr.requestHomeSpace();
      expect(fake.experimentalPanels, isEmpty);
    });

    test('panel ids open side by side; the same id replaces', () async {
      await xr.requestFullSpace();
      final first = await xr.openExperimentalPanel(entrypoint: 'secondPanel');
      expect(first.id, kXrDefaultPanelId);
      await xr.openExperimentalPanel(id: 'bar', entrypoint: 'toolbar');
      await xr.openExperimentalPanel(
        id: 'bar',
        entrypoint: 'toolbar',
        placement: XrPanelPlacement.below,
      );
      expect(fake.experimentalPanels.keys, [kXrDefaultPanelId, 'bar']);
      expect(fake.experimentalPanels['bar']?.placement, XrPanelPlacement.below);

      await xr.closeExperimentalPanel(id: 'bar');
      expect(fake.experimentalPanels.keys, [kXrDefaultPanelId]);
      await xr.closeExperimentalPanel(id: 'missing');
      expect(fake.experimentalPanels.keys, [kXrDefaultPanelId]);
      await xr.closeExperimentalPanel();
      expect(fake.experimentalPanels, isEmpty);
    });

    test('panel count is capped and blank ids are rejected', () async {
      await xr.requestFullSpace();
      for (var i = 0; i < kXrMaxExperimentalPanels; i++) {
        await xr.openExperimentalPanel(id: 'p$i', entrypoint: 'secondPanel');
      }
      await expectLater(
        xr.openExperimentalPanel(id: 'extra', entrypoint: 'secondPanel'),
        throwsA(isA<XrException>()),
      );
      // Replacing an open id is still allowed at the cap.
      await xr.openExperimentalPanel(id: 'p0', entrypoint: 'secondPanel');
      expect(fake.experimentalPanels, hasLength(kXrMaxExperimentalPanels));
      expect(
        () => xr.openExperimentalPanel(id: ' ', entrypoint: 'secondPanel'),
        throwsArgumentError,
      );
    });
  });

  group('tracking', () {
    late FakeXrKitPlatform fake;
    late XrKit xr;

    setUp(() {
      fake = FakeXrKitPlatform.headset();
      xr = XrKit(platform: fake);
    });

    tearDown(() => xr.dispose());

    test('head pose needs the permission', () async {
      await expectLater(
        xr.headPose(),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.permissionDenied,
          ),
        ),
      );
      expect(await xr.requestPermission(XrPermission.headTracking), isTrue);
      expect(await xr.hasPermission(XrPermission.headTracking), isTrue);
      final head = await xr.headPose();
      expect(head.trackingState, XrTrackingState.tracking);
      expect(head.pose.position.y, 1.6);
    });

    test('a declined permission stays denied', () async {
      fake.grantOnRequest = false;
      expect(
        await xr.requestPermission(XrPermission.sceneUnderstanding),
        isFalse,
      );
      await expectLater(
        xr.createAnchor(XrPose.identity),
        throwsA(isA<XrException>()),
      );
    });

    test('hands need the permission and report what the device sees', () async {
      await expectLater(
        xr.hand(XrHandSide.left),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.permissionDenied,
          ),
        ),
      );
      await xr.requestPermission(XrPermission.handTracking);
      expect((await xr.hand(XrHandSide.left)).isTracked, isFalse);

      fake.hands[XrHandSide.right] = const XrHand(
        side: XrHandSide.right,
        trackingState: XrTrackingState.tracking,
        joints: {
          XrHandJoint.thumbTip: XrPose(XrVector3(0, 0, 0)),
          XrHandJoint.indexTip: XrPose(XrVector3(0.01, 0, 0)),
        },
      );
      final right = await xr.hand(XrHandSide.right);
      expect(right.isPinching(), isTrue);
      expect(right.pinchDistance, closeTo(0.01, 1e-9));
    });

    test('anchors are created, read and detached', () async {
      await xr.requestPermission(XrPermission.sceneUnderstanding);
      const at = XrPose(XrVector3(0, 1, -1));
      final a = await xr.createAnchor(at, label: 'A');
      final b = await xr.createAnchor(XrPose.identity);
      expect(a.id, isNot(b.id));
      expect((await xr.anchor(a.id))?.pose, at);
      expect(fake.anchorLabels, {a.id: 'A'});

      await xr.detachAnchor(id: a.id);
      expect(await xr.anchor(a.id), isNull);
      expect(await xr.anchor(b.id), isNotNull);
      await xr.detachAnchor();
      expect(fake.anchors, isEmpty);
    });
  });

  group('sound', () {
    late FakeXrKitPlatform fake;
    late XrKit xr;

    setUp(() {
      fake = FakeXrKitPlatform.headset()
        ..grantedPermissions.add(XrPermission.sceneUnderstanding);
      xr = XrKit(platform: fake);
    });

    tearDown(() => xr.dispose());

    test('needs exactly one source and a volume from 0 to 1', () async {
      expect(() => xr.loadSound(), throwsArgumentError);
      expect(
        () => xr.loadSound(asset: 'a.wav', path: '/a.wav'),
        throwsArgumentError,
      );
      final sound = await xr.loadSound(asset: 'assets/chime.wav');
      expect(() => xr.playSound(sound, volume: 1.5), throwsRangeError);
      expect(() => xr.playSound(sound, volume: double.nan), throwsRangeError);
    });

    test('a missing asset is notFound', () async {
      await expectLater(
        xr.loadSound(asset: 'assets/nope.wav'),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.notFound,
          ),
        ),
      );
    });

    test('plays at the panel or an anchor; detaching stops it', () async {
      final sound = await xr.loadSound(asset: 'assets/chime.wav');
      final atPanel = await xr.playSound(sound);
      expect(atPanel.anchorId, isNull);
      expect(atPanel.spatial, isTrue);

      final anchor = await xr.createAnchor(XrPose.identity);
      final atAnchor = await xr.playSound(
        sound,
        anchorId: anchor.id,
        volume: 0.4,
        loop: true,
      );
      expect(fake.playing.keys, [atPanel.id, atAnchor.id]);
      expect(fake.volumes[atAnchor.id], 0.4);

      await xr.detachAnchor(id: anchor.id);
      expect(fake.playing.keys, [atPanel.id]);
      await xr.stopSound(atPanel);
      expect(fake.playing, isEmpty);
    });

    test('an unknown anchor or unloaded sound is notFound', () async {
      final sound = await xr.loadSound(asset: 'assets/chime.wav');
      final notFound = throwsA(
        isA<XrException>().having((e) => e.code, 'code', XrErrorCode.notFound),
      );
      await expectLater(xr.playSound(sound, anchorId: 'gone'), notFound);
      await xr.unloadSound(sound);
      await expectLater(xr.playSound(sound), notFound);
    });

    test('reports stereo when spatial audio is unavailable', () async {
      fake.spatialAudio = false;
      final sound = await xr.loadSound(asset: 'assets/chime.wav');
      expect((await xr.playSound(sound)).spatial, isFalse);
    });
  });

  group('planes', () {
    test('need scene understanding and return the detected surfaces', () async {
      final fake = FakeXrKitPlatform.headset();
      final xr = XrKit(platform: fake);
      addTearDown(xr.dispose);
      await expectLater(
        xr.planes(),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.permissionDenied,
          ),
        ),
      );
      fake.grantedPermissions.add(XrPermission.sceneUnderstanding);
      expect(await xr.planes(), isEmpty);
      const table = XrPlane(
        id: 'p1',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.table,
        centerPose: XrPose(XrVector3(0, 0.7, -1)),
        width: 1.2,
        depth: 0.6,
        trackingState: XrTrackingState.tracking,
      );
      fake.detectedPlanes.add(table);
      expect(await xr.planes(), [table]);
      expect(table.area, closeTo(0.72, 1e-9));
    });

    test('hit test finds the surface along a ray, nearest first', () async {
      final fake = FakeXrKitPlatform.headset()
        ..grantedPermissions.add(XrPermission.sceneUnderstanding);
      final xr = XrKit(platform: fake);
      addTearDown(xr.dispose);
      const floor = XrPlane(
        id: 'floor',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.floor,
        centerPose: XrPose(XrVector3(0, -1.6, 0)),
        width: 10,
        depth: 10,
        trackingState: XrTrackingState.tracking,
      );
      const table = XrPlane(
        id: 'table',
        type: XrPlaneType.horizontalUp,
        label: XrPlaneLabel.table,
        centerPose: XrPose(XrVector3(0, -0.9, -1)),
        width: 1,
        depth: 1,
        trackingState: XrTrackingState.tracking,
      );
      fake.detectedPlanes.addAll([floor, table]);

      final down = await xr.hitTest(XrVector3.zero, const XrVector3(0, -1, -1));
      expect(down.map((h) => h.planeId), ['table', 'floor']);
      expect(down.first.pose.position.y, closeTo(-0.9, 1e-9));
      expect(down.first.pose.position.z, closeTo(-0.9, 1e-9));
      expect(down.first.distance, closeTo(0.9 * 1.41421356237, 1e-6));

      expect(
        await xr.hitTest(XrVector3.zero, const XrVector3(0, 1, 0)),
        isEmpty,
      );
      expect(
        () => xr.hitTest(XrVector3.zero, XrVector3.zero),
        throwsArgumentError,
      );
    });
  });

  test('a saved layout comes back after a restart', () async {
    final fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.add(XrPermission.sceneUnderstanding);
    await fake.requestFullSpace();
    final xr = XrKit(platform: fake);
    addTearDown(xr.dispose);

    const desk = XrPose(XrVector3(0.5, -0.4, -1.2));
    final anchor = await xr.createAnchor(desk, persist: true);
    final saved = anchor.persistentId!;
    await xr.setMainPanelPose(XrPose.identity);
    final mainRel = await xr.mainPanelPose(anchorId: anchor.id);
    expect(mainRel.position, const XrVector3(-0.5, 0.4, 1.2));
    await xr.openExperimentalPanel(
      id: 'today',
      entrypoint: 'p',
      parent: XrPanelParent.anchor,
      anchorId: anchor.id,
      pose: const XrPose(XrVector3(0.6, 0, 0)),
    );

    fake.simulateRestart();
    expect(await xr.persistedAnchorIds(), [saved]);
    final back = await xr.restoreAnchor(saved);
    expect(back!.pose, desk);
    await xr.setMainPanelPose(mainRel, anchorId: back.id);
    expect(fake.mainPanel.position.distanceTo(XrVector3.zero), lessThan(1e-9));
    final panel = await xr.openExperimentalPanel(
      id: 'today',
      entrypoint: 'p',
      parent: XrPanelParent.anchor,
      anchorId: back.id,
      pose: const XrPose(XrVector3(0.6, 0, 0)),
    );
    expect(panel.anchorId, back.id);

    // Detaching the anchor closes the panels on it.
    await xr.detachAnchor(id: back.id);
    expect(fake.experimentalPanels, isEmpty);

    fake.recognisesRoom = false;
    expect(await xr.restoreAnchor(saved), isNull);
    await xr.unpersistAnchor(saved);
    expect(await xr.persistedAnchorIds(), isEmpty);
    expect(
      () => xr.openExperimentalPanel(entrypoint: 'p', anchorId: 'a'),
      throwsArgumentError,
    );
    expect(
      () => xr.openExperimentalPanel(
        entrypoint: 'p',
        parent: XrPanelParent.anchor,
      ),
      throwsArgumentError,
    );
  });

  test('QR codes need scene understanding', () async {
    final fake = FakeXrKitPlatform.headset();
    final xr = XrKit(platform: fake);
    addTearDown(xr.dispose);
    await expectLater(
      xr.qrCodes(),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.permissionDenied,
        ),
      ),
    );
    fake.grantedPermissions.add(XrPermission.sceneUnderstanding);
    expect(await xr.qrCodes(), isEmpty);
    const code = XrQrCode(
      id: 'q1',
      data: 'https://example.com',
      centerPose: XrPose(XrVector3(0, 0, -1)),
      width: 0.1,
      height: 0.1,
      trackingState: XrTrackingState.tracking,
    );
    fake.visibleQrCodes.add(code);
    expect(await xr.qrCodes(), [code]);
  });

  test(
    'display blend mode is additive on the glasses, none on a phone',
    () async {
      final glasses = XrKit(platform: FakeXrKitPlatform.headset());
      addTearDown(glasses.dispose);
      expect(await glasses.displayBlendMode(), XrDisplayBlendMode.additive);
      final phone = XrKit(platform: FakeXrKitPlatform());
      addTearDown(phone.dispose);
      expect(await phone.displayBlendMode(), XrDisplayBlendMode.noDisplay);
    },
  );

  group('models', () {
    late FakeXrKitPlatform fake;
    late XrKit xr;
    final notFound = throwsA(
      isA<XrException>().having((e) => e.code, 'code', XrErrorCode.notFound),
    );

    setUp(() {
      fake = FakeXrKitPlatform.headset()
        ..grantedPermissions.add(XrPermission.sceneUnderstanding);
      xr = XrKit(platform: fake);
    });

    tearDown(() => xr.dispose());

    test('interactive models report taps and drags', () async {
      await xr.requestFullSpace();
      final model = await xr.loadModel(asset: 'assets/cube.glb');
      final cube = await xr.placeModel(model, XrPose.identity);
      final events = <XrModelEvent>[];
      final sub = xr.modelEvents.listen(events.add);
      addTearDown(sub.cancel);

      fake.tapModel(cube.id); // Not interactive yet.
      await xr.setModelInteraction(cube, movable: false);
      expect(fake.modelInteraction[cube.id], (false, true));
      fake.tapModel(cube.id);
      fake.dragModel(cube.id, const XrPose(XrVector3(1, 0, 0)));
      await xr.setModelInteraction(cube);
      const there = XrPose(XrVector3(0, 0, -2));
      fake.dragModel(cube.id, there);
      await pumpEventQueue();
      expect(events.map((e) => e.kind), [
        XrModelEventKind.tap,
        XrModelEventKind.moveStart,
        XrModelEventKind.moveEnd,
      ]);
      expect(events.last.pose, there);
      expect(events.last.instanceId, cube.id);

      await xr.setModelInteraction(cube, movable: false, tappable: false);
      expect(fake.modelInteraction, isEmpty);
      await xr.removeModel(cube);
      await expectLater(xr.setModelInteraction(cube), notFound);
    });

    test('needs exactly one source and a positive scale', () async {
      expect(() => xr.loadModel(), throwsArgumentError);
      expect(
        () => xr.loadModel(asset: 'a.glb', path: '/a.glb'),
        throwsArgumentError,
      );
      final model = await xr.loadModel(asset: 'assets/cube.glb');
      expect(
        () => xr.placeModel(model, XrPose.identity, scale: 0),
        throwsArgumentError,
      );
      expect(
        () => xr.placeModel(model, XrPose.identity, scale: double.infinity),
        throwsArgumentError,
      );
      await expectLater(xr.loadModel(asset: 'assets/nope.glb'), notFound);
    });

    test('placing needs Full Space', () async {
      final model = await xr.loadModel(asset: 'assets/cube.glb');
      await expectLater(
        xr.placeModel(model, XrPose.identity),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.unsupported,
          ),
        ),
      );
    });

    test(
      'places, moves and removes; detaching the anchor removes its models',
      () async {
        await xr.requestFullSpace();
        final model = await xr.loadModel(asset: 'assets/cube.glb');
        const ahead = XrPose(XrVector3(0, 1.5, -1));
        final free = await xr.placeModel(model, ahead, scale: 2);
        expect(free.anchorId, isNull);
        expect(free.size, const XrVector3(0.2, 0.2, 0.2));
        expect(fake.modelPoses[free.id], (ahead, 2.0));

        final anchor = await xr.createAnchor(ahead);
        final pinned = await xr.placeModel(
          model,
          XrPose.identity,
          anchorId: anchor.id,
        );
        expect(fake.placedModels.keys, [free.id, pinned.id]);

        await xr.moveModel(free, XrPose.identity, scale: 0.5);
        expect(fake.modelPoses[free.id], (XrPose.identity, 0.5));

        await xr.detachAnchor(id: anchor.id);
        expect(fake.placedModels.keys, [free.id]);
        await xr.removeModel(free);
        expect(fake.placedModels, isEmpty);
        await expectLater(xr.moveModel(free, XrPose.identity), notFound);
      },
    );

    test('an unknown anchor or unloaded model is notFound', () async {
      await xr.requestFullSpace();
      final model = await xr.loadModel(asset: 'assets/cube.glb');
      await expectLater(
        xr.placeModel(model, XrPose.identity, anchorId: 'gone'),
        notFound,
      );
      await xr.placeModel(model, XrPose.identity);
      await xr.unloadModel(model);
      expect(fake.placedModels, isEmpty);
      await expectLater(xr.placeModel(model, XrPose.identity), notFound);
    });

    test('environment needs Full Space and a loaded model', () async {
      final room = await xr.loadModel(asset: 'assets/cube.glb');
      await expectLater(
        xr.setEnvironment(room),
        throwsA(
          isA<XrException>().having(
            (e) => e.code,
            'code',
            XrErrorCode.unsupported,
          ),
        ),
      );
      await xr.requestFullSpace();
      await xr.setEnvironment(room);
      expect(fake.environment, room);
      // Unloading the model in use restores the default.
      await xr.unloadModel(room);
      expect(fake.environment, isNull);
      await expectLater(xr.setEnvironment(room), notFound);
      await xr.setEnvironment(null);
    });

    test('passthrough opacity is 0 to 1, or null for no preference', () async {
      await xr.requestFullSpace();
      expect(() => xr.setPassthroughOpacity(1.5), throwsRangeError);
      await xr.setPassthroughOpacity(0.25);
      expect(await xr.passthroughOpacity(), 0.25);
      await xr.setPassthroughOpacity(null);
      expect(await xr.passthroughOpacity(), 1);
    });

    test('panel depth testing is the app\'s choice', () async {
      expect(fake.panelDepthTest, isNull);
      await xr.setPanelDepthTest(true);
      expect(fake.panelDepthTest, isTrue);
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
