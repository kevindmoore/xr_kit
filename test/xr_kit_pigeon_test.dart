import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xr_kit/src/messages.g.dart';
import 'package:xr_kit/src/types.dart' show kXrKitSchemaVersion;
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit/xr_kit_pigeon.dart';

CapabilitiesMessage _message({
  int schemaVersion = kXrKitSchemaVersion,
  bool spatial = false,
  SpaceModeMessage? mode,
  String? sessionMessage,
}) => CapabilitiesMessage(
  schemaVersion: schemaVersion,
  spatialApiSupported: spatial,
  spatialApiVersion: spatial ? 1 : 0,
  openXrSupported: false,
  openXrVersion: 0,
  activityAttached: true,
  spaceMode:
      mode ??
      (spatial ? SpaceModeMessage.unknown : SpaceModeMessage.unavailable),
  canRequestFullSpace: mode == SpaceModeMessage.home,
  canRequestHomeSpace: mode == SpaceModeMessage.full,
  sdkInt: 34,
  deviceModel: 'Pixel 5',
  sessionMessage: sessionMessage,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('converts a phone snapshot', () async {
    final plugin = PigeonXrKit(api: _FakeHostApi(capabilities: _message()));
    final caps = await plugin.capabilities();

    expect(caps.isXrDevice, isFalse);
    expect(caps.spaceMode, XrSpaceMode.unavailable);
    expect(caps.deviceModel, 'Pixel 5');
    expect(caps.sdkInt, 34);
  });

  test('converts a spatial snapshot', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(capabilities: _message(spatial: true)),
    );
    final caps = await plugin.capabilities();

    expect(caps.isXrDevice, isTrue);
    expect(caps.spaceMode, XrSpaceMode.unknown);
  });

  test('converts Home and Full Space with request flags', () {
    final home = PigeonXrKit.fromMessage(
      _message(spatial: true, mode: SpaceModeMessage.home),
    );
    expect(home.spaceMode, XrSpaceMode.home);
    expect(home.canRequestFullSpace, isTrue);
    expect(home.canRequestHomeSpace, isFalse);

    final full = PigeonXrKit.fromMessage(
      _message(spatial: true, mode: SpaceModeMessage.full),
    );
    expect(full.spaceMode, XrSpaceMode.full);
    expect(full.canRequestHomeSpace, isTrue);
  });

  test('carries the session failure reason', () {
    final caps = PigeonXrKit.fromMessage(
      _message(spatial: true, sessionMessage: 'apk missing'),
    );
    expect(caps.sessionMessage, 'apk missing');
  });

  test('rejects a mismatched schema', () {
    expect(
      () => PigeonXrKit.fromMessage(_message(schemaVersion: 99)),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.schemaMismatch,
        ),
      ),
    );
  });

  test('missing host returns the unavailable fallback', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(error: PlatformException(code: 'channel-error')),
    );
    expect(await plugin.capabilities(), XrCapabilities.unavailable);
  });

  test('host error codes map to typed exceptions', () async {
    for (final code in [
      'unsupported',
      'permissionDenied',
      'activityDetached',
      'sessionLost',
    ]) {
      final plugin = PigeonXrKit(
        api: _FakeHostApi(
          error: PlatformException(code: code, message: 'm'),
        ),
      );
      await expectLater(
        plugin.requestFullSpace(),
        throwsA(isA<XrException>().having((e) => e.code.name, 'code', code)),
      );
    }
  });

  test(
    'experimental panel passes id, entrypoint, mode, placement and size',
    () async {
      final api = _FakeHostApi();
      final plugin = PigeonXrKit(api: api);
      final panel = await plugin.openExperimentalPanel(
        id: 'toolbar',
        entrypoint: 'secondPanel',
        libraryUri: 'package:app/panel.dart',
        renderMode: XrPanelRenderMode.texture,
        placement: XrPanelPlacement.below,
        widthPx: 640,
        heightPx: 160,
      );
      expect(api.openedId, 'toolbar');
      expect(api.openedEntrypoint, 'secondPanel');
      expect(api.openedLibrary, 'package:app/panel.dart');
      expect(api.openedMode, PanelRenderModeMessage.texture);
      expect(api.openedPlacement, PanelPlacementMessage.below);
      expect(panel.id, 'toolbar');
      expect(panel.startup, const Duration(milliseconds: 420));
      expect(panel.renderMode, XrPanelRenderMode.texture);
      expect(panel.placement, XrPanelPlacement.below);
      expect(panel.widthPx, 640);
      expect(panel.heightPx, 160);

      await plugin.closeExperimentalPanel(id: 'toolbar');
      expect(api.closedIds, ['toolbar']);
      await plugin.closeExperimentalPanel();
      expect(api.closedIds, ['toolbar', null]);
    },
  );

  test('experimental panel opens at a pose and reports where it is', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    expect(api.openedPose, isNull);
    await plugin.openExperimentalPanel(
      id: 'today',
      entrypoint: 'todayPanel',
      renderMode: XrPanelRenderMode.texture,
      placement: XrPanelPlacement.right,
      widthPx: 640,
      heightPx: 860,
      pose: const XrPose(XrVector3(0.9, 0.1, 0.2)),
    );
    expect(api.openedPose?.px, 0.9);
    expect(api.openedPose?.py, 0.1);
    expect(api.openedPose?.pz, 0.2);
    expect(api.openedPose?.qw, 1);

    expect(await plugin.experimentalPanelPose('today'), isNull);
    api.panelPose = PoseMessage(
      px: 1,
      py: 2,
      pz: 3,
      qx: 0,
      qy: 0,
      qz: 0,
      qw: 1,
    );
    final pose = await plugin.experimentalPanelPose('today');
    expect(api.poseAskedFor, 'today');
    expect(pose?.position.x, 1);
    expect(pose?.position.z, 3);
    expect(api.openedRestore, isTrue);

    await plugin.openExperimentalPanel(
      id: 'today',
      entrypoint: 'todayPanel',
      renderMode: XrPanelRenderMode.texture,
      placement: XrPanelPlacement.right,
      widthPx: 640,
      heightPx: 860,
      restoreLastPose: false,
    );
    expect(api.openedRestore, isFalse);
    expect(api.openedPin, isFalse);
    expect(api.openedParent, PanelParentMessage.mainPanel);

    final fixed = await plugin.openExperimentalPanel(
      id: 'today',
      entrypoint: 'todayPanel',
      renderMode: XrPanelRenderMode.texture,
      placement: XrPanelPlacement.right,
      widthPx: 640,
      heightPx: 860,
      parent: XrPanelParent.activitySpace,
    );
    expect(api.openedParent, PanelParentMessage.activitySpace);
    expect(fixed.parent, XrPanelParent.activitySpace);

    final pinned = await plugin.openExperimentalPanel(
      id: 'today',
      entrypoint: 'todayPanel',
      renderMode: XrPanelRenderMode.texture,
      placement: XrPanelPlacement.right,
      widthPx: 640,
      heightPx: 860,
      parent: XrPanelParent.anchor,
      anchorId: 'a1',
    );
    expect(api.openedParent, PanelParentMessage.anchor);
    expect(api.openedAnchor, 'a1');
    expect(pinned.anchorId, 'a1');
    await plugin.forgetExperimentalPanelPose(id: 'today');
    await plugin.forgetExperimentalPanelPose();
    expect(api.forgotten, ['today', null]);
  });

  test('saved anchors and the main panel pose map to messages', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    final saved = await plugin.createAnchor(XrPose.identity, persist: true);
    expect(saved.persistentId, 'uuid-1');
    expect((await plugin.createAnchor(XrPose.identity)).persistentId, isNull);

    final back = await plugin.restoreAnchor(
      'uuid-1',
      timeout: const Duration(seconds: 3),
    );
    expect(api.restoreTimeoutMs, 3000);
    expect(back?.persistentId, 'uuid-1');
    expect(back?.pose.position.z, -2);
    expect(await plugin.restoreAnchor('other', timeout: Duration.zero), isNull);
    expect(await plugin.persistedAnchorIds(), ['uuid-1']);
    await plugin.unpersistAnchor('uuid-1');
    expect(api.unpersisted, ['uuid-1']);

    final main = await plugin.mainPanelPose(anchorId: 'a2');
    expect(api.mainPanelAnchor, 'a2');
    expect(main.position.x, 0.1);
    await plugin.setMainPanelPose(const XrPose(XrVector3(0, 1, 0)));
    expect(api.mainPanelAnchor, isNull);
    expect(api.mainPanelSet?.py, 1);
  });

  test('model input, events and QR codes map to and from messages', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    const cube = XrModelInstance(
      id: 'm1',
      model: XrModel(1, 'assets/cube.glb'),
      size: XrVector3.zero,
    );
    await plugin.setModelInteraction(cube, movable: true, tappable: false);
    expect(api.interactions, ['m1 true false']);

    final event = PigeonXrKit.modelEventFromMessage(
      ModelEventMessage(
        instanceId: 'm1',
        kind: ModelEventKindMessage.moveEnd,
        pose: PoseMessage(px: 1, py: 2, pz: 3, qx: 0, qy: 0, qz: 0, qw: 1),
      ),
    );
    expect(event.kind, XrModelEventKind.moveEnd);
    expect(event.pose.position, const XrVector3(1, 2, 3));

    final codes = await plugin.qrCodes();
    expect(codes.single.data, 'hello');
    expect(codes.single.width, 0.12);
    expect(codes.single.trackingState, XrTrackingState.paused);
    expect(codes.single.centerPose.position.z, -1);
  });

  test('display blend mode and hit test map from messages', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    expect(await plugin.displayBlendMode(), XrDisplayBlendMode.additive);

    final hits = await plugin.hitTest(
      const XrVector3(0, 0, 0),
      const XrVector3(0, -1, -1),
    );
    expect(api.ray, [0, 0, 0, 0, -1, -1]);
    expect(hits, hasLength(1));
    expect(hits.single.planeId, 'p1');
    expect(hits.single.distance, 1.2);
    expect(hits.single.pose.position.y, -0.8);
  });

  test('tracking calls map to and from messages', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    expect(await plugin.requestPermission(XrPermission.headTracking), isTrue);
    await plugin.requestPermission(XrPermission.sceneUnderstanding);
    expect(api.requestedPermissions, [
      XrPermissionMessage.headTracking,
      XrPermissionMessage.sceneUnderstanding,
    ]);

    final head = await plugin.headPose();
    expect(head.trackingState, XrTrackingState.paused);
    expect(head.pose.position, const XrVector3(0, 1.5, 0));

    const at = XrPose(XrVector3(0.5, 1, -2), XrQuaternion(0, 1, 0, 0));
    final anchor = await plugin.createAnchor(at, label: 'Here');
    expect(anchor.id, 'a1');
    expect(api.anchorLabel, 'Here');
    expect(anchor.pose, at);
    expect(api.anchoredAt?.qy, 1);

    final later = await plugin.anchor('a1');
    expect(later?.trackingState, XrTrackingState.stopped);
    expect(later?.pose.position, const XrVector3(1, 2, 3));
    expect(await plugin.anchor('gone'), isNull);

    await plugin.detachAnchor(id: 'a1');
    await plugin.detachAnchor();
    expect(api.detachedIds, ['a1', null]);
  });

  test('hands unpack joints in order', () async {
    final api = _FakeHostApi();
    final plugin = PigeonXrKit(api: api);
    final hand = await plugin.hand(XrHandSide.right);
    expect(api.handAsked, HandSideMessage.right);
    expect(hand.side, XrHandSide.right);
    expect(hand.isTracked, isTrue);
    expect(hand.joints, hasLength(26));
    expect(hand.joints[XrHandJoint.indexTip]?.position.x, closeTo(0.10, 1e-9));
    expect(hand.pinchDistance, closeTo(0.05, 1e-9));
    expect(hand.isPinching(), isFalse);
    expect(hand.isPinching(threshold: 0.06), isTrue);

    final lost = PigeonXrKit.handFromMessage(
      HandMessage(
        side: HandSideMessage.left,
        trackingState: TrackingStateMessage.paused,
        joints: [],
      ),
    );
    expect(lost.isTracked, isFalse);
    expect(lost.pinchDistance, isNull);
    expect(lost.isPinching(), isFalse);
  });

  test('tracking errors are typed', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(
        error: PlatformException(code: 'permissionDenied', message: 'x'),
      ),
    );
    await expectLater(
      plugin.headPose(),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.permissionDenied,
        ),
      ),
    );
  });

  test('experimental panel errors are typed', () async {
    final plugin = PigeonXrKit(
      api: _FakeHostApi(
        error: PlatformException(code: 'unsupported', message: 'Full Space'),
      ),
    );
    await expectLater(
      plugin.openExperimentalPanel(
        id: 'a',
        entrypoint: 'x',
        renderMode: XrPanelRenderMode.surface,
        placement: XrPanelPlacement.right,
        widthPx: 720,
        heightPx: 900,
      ),
      throwsA(
        isA<XrException>().having(
          (e) => e.code,
          'code',
          XrErrorCode.unsupported,
        ),
      ),
    );
  });

  test('sounds cross the bridge with their ids and options', () async {
    final api = _FakeHostApi();
    final xr = PigeonXrKit(api: api);
    final sound = await xr.loadSound(asset: 'assets/chime.wav');
    expect(sound, const XrSound(7, 'assets/chime.wav'));
    final stream = await xr.playSound(
      sound,
      anchorId: 'a1',
      volume: 0.5,
      loop: true,
    );
    expect(stream, const XrSoundStream(id: 42, spatial: true, anchorId: 'a1'));
    await xr.stopSound(stream);
    await xr.unloadSound();
    expect(api.soundCalls, [
      'load assets/chime.wav',
      'play 7 at a1 v0.5 loop true',
      'stop 42',
      'unload null',
    ]);
  });

  test('planes unpack type, label, pose and outline', () async {
    final xr = PigeonXrKit(api: _FakeHostApi());
    final planes = await xr.planes();
    expect(planes, hasLength(1));
    final p = planes.single;
    expect(p.id, 'p1');
    expect(p.type, XrPlaneType.horizontalUp);
    expect(p.label, XrPlaneLabel.floor);
    expect(p.centerPose.position, const XrVector3(0, -1.5, 0));
    expect((p.width, p.depth), (3.0, 2.0));
    expect(p.polygon, const [
      XrVector3(-1.5, 0, -1),
      XrVector3(1.5, 0, -1),
      XrVector3(1.5, 0, 1),
    ]);
    expect(p.trackingState, XrTrackingState.paused);
  });

  test('models cross the bridge with their ids, poses and options', () async {
    final api = _FakeHostApi();
    final xr = PigeonXrKit(api: api);
    final model = await xr.loadModel(asset: 'assets/cube.glb');
    expect(model, const XrModel(3, 'assets/cube.glb'));
    const pose = XrPose(XrVector3(1, 2, 3));
    final placed = await xr.placeModel(model, pose, anchorId: 'a1', scale: 2);
    expect(
      placed,
      const XrModelInstance(
        id: 'm1',
        model: XrModel(3, 'assets/cube.glb'),
        size: XrVector3(0.2, 0.4, 0.6),
        anchorId: 'a1',
      ),
    );
    await xr.moveModel(placed, XrPose.identity, scale: 0.5);
    await xr.removeModel(placed);
    await xr.unloadModel();
    await xr.setEnvironment(model);
    await xr.setPassthroughOpacity(null);
    expect(await xr.passthroughOpacity(), 0.5);
    await xr.setPanelDepthTest(true);
    expect(api.modelCalls, [
      'load assets/cube.glb',
      'place 3 at a1 (1.0, 2.0, 3.0) x2.0',
      'move m1 (0.0, 0.0, 0.0) x0.5',
      'remove m1',
      'unload null',
      'environment 3',
      'passthrough null',
      'depthTest true',
    ]);
  });

  test('notFound from the host maps to XrErrorCode.notFound', () {
    final e = PigeonXrKit.toXrException(PlatformException(code: 'notFound'));
    expect(e.code, XrErrorCode.notFound);
  });

  test('unrecognised host codes map to unknown', () {
    final e = PigeonXrKit.toXrException(PlatformException(code: 'weird'));
    expect(e.code, XrErrorCode.unknown);
  });
}

class _FakeHostApi implements XrKitHostApi {
  _FakeHostApi({this.capabilities, this.error});

  final CapabilitiesMessage? capabilities;
  final PlatformException? error;

  @override
  Future<CapabilitiesMessage> getCapabilities() async {
    if (error != null) throw error!;
    return capabilities!;
  }

  @override
  Future<void> requestFullSpace() async {
    if (error != null) throw error!;
  }

  @override
  Future<void> requestHomeSpace() async {
    if (error != null) throw error!;
  }

  String? openedId;
  String? openedEntrypoint;
  String? openedLibrary;
  PanelRenderModeMessage? openedMode;
  PanelPlacementMessage? openedPlacement;
  final List<String?> closedIds = [];
  PoseMessage? openedPose;
  PoseMessage? panelPose;
  String? poseAskedFor;
  bool? openedRestore;
  bool? openedPin;
  PanelParentMessage? openedParent;
  String? openedAnchor;
  final List<String> interactions = [];

  @override
  Future<void> setModelInteraction(
    String instanceId,
    bool movable,
    bool tappable,
  ) async => interactions.add('$instanceId $movable $tappable');

  @override
  Future<List<QrCodeMessage>> getQrCodes() async {
    if (error != null) throw error!;
    return [
      QrCodeMessage(
        id: 'q1',
        data: 'hello',
        centerPose: PoseMessage(
          px: 0,
          py: 0,
          pz: -1,
          qx: 0,
          qy: 0,
          qz: 0,
          qw: 1,
        ),
        width: 0.12,
        height: 0.12,
        trackingState: TrackingStateMessage.paused,
      ),
    ];
  }

  final List<String?> forgotten = [];
  List<double>? ray;

  @override
  Future<void> forgetSecondaryPanelPose(String? id) async => forgotten.add(id);

  @override
  Future<DisplayBlendModeMessage> getDisplayBlendMode() async =>
      DisplayBlendModeMessage.additive;

  @override
  Future<List<HitMessage>> hitTest(
    double ox,
    double oy,
    double oz,
    double dx,
    double dy,
    double dz,
  ) async {
    if (error != null) throw error!;
    ray = [ox, oy, oz, dx, dy, dz];
    return [
      HitMessage(
        pose: PoseMessage(
          px: 0,
          py: -0.8,
          pz: -0.8,
          qx: 0,
          qy: 0,
          qz: 0,
          qw: 1,
        ),
        distance: 1.2,
        planeId: 'p1',
      ),
    ];
  }

  @override
  Future<PoseMessage?> getSecondaryPanelPose(String id) async {
    if (error != null) throw error!;
    poseAskedFor = id;
    return panelPose;
  }

  @override
  Future<SecondaryPanelMessage> openSecondaryPanel(
    String id,
    String entrypoint,
    String? libraryUri,
    PanelRenderModeMessage renderMode,
    PanelPlacementMessage placement,
    int widthPx,
    int heightPx,
    PoseMessage? pose,
    bool restoreLastPose,
    bool pinToSurfaces,
    PanelParentMessage parent,
    String? anchorId,
  ) async {
    if (error != null) throw error!;
    openedParent = parent;
    openedAnchor = anchorId;
    openedRestore = restoreLastPose;
    openedPin = pinToSurfaces;
    openedId = id;
    openedPose = pose;
    openedEntrypoint = entrypoint;
    openedLibrary = libraryUri;
    openedMode = renderMode;
    openedPlacement = placement;
    return SecondaryPanelMessage(
      id: id,
      startupMs: 420,
      widthPx: widthPx,
      heightPx: heightPx,
      renderMode: renderMode,
      placement: placement,
    );
  }

  @override
  Future<void> closeSecondaryPanel(String? id) async {
    if (error != null) throw error!;
    closedIds.add(id);
  }

  final List<XrPermissionMessage> requestedPermissions = [];
  PoseMessage? anchoredAt;
  String? anchorLabel;
  final List<String?> detachedIds = [];

  @override
  Future<bool> hasPermission(XrPermissionMessage permission) async => false;

  @override
  Future<bool> requestPermission(XrPermissionMessage permission) async {
    if (error != null) throw error!;
    requestedPermissions.add(permission);
    return true;
  }

  @override
  Future<TrackedPoseMessage> getHeadPose() async {
    if (error != null) throw error!;
    return TrackedPoseMessage(
      pose: PoseMessage(px: 0, py: 1.5, pz: 0, qx: 0, qy: 0, qz: 0, qw: 1),
      trackingState: TrackingStateMessage.paused,
    );
  }

  @override
  Future<AnchorMessage> createAnchor(
    PoseMessage pose,
    String? label,
    bool persist,
  ) async {
    if (error != null) throw error!;
    anchoredAt = pose;
    anchorLabel = label;
    return AnchorMessage(
      id: 'a1',
      pose: pose,
      trackingState: TrackingStateMessage.tracking,
      persistentId: persist ? 'uuid-1' : null,
    );
  }

  int? restoreTimeoutMs;
  final List<String> unpersisted = [];
  String? mainPanelAnchor;
  PoseMessage? mainPanelSet;

  @override
  Future<AnchorMessage?> restoreAnchor(
    String persistentId,
    int timeoutMs,
  ) async {
    restoreTimeoutMs = timeoutMs;
    return persistentId == 'uuid-1'
        ? AnchorMessage(
            id: 'a2',
            pose: PoseMessage(px: 0, py: 0, pz: -2, qx: 0, qy: 0, qz: 0, qw: 1),
            trackingState: TrackingStateMessage.tracking,
            persistentId: persistentId,
          )
        : null;
  }

  @override
  Future<void> unpersistAnchor(String persistentId) async =>
      unpersisted.add(persistentId);

  @override
  Future<List<String>> getPersistedAnchorIds() async => ['uuid-1'];

  @override
  Future<PoseMessage> getMainPanelPose(String? anchorId) async {
    mainPanelAnchor = anchorId;
    return PoseMessage(px: 0.1, py: 0, pz: -1, qx: 0, qy: 0, qz: 0, qw: 1);
  }

  @override
  Future<void> setMainPanelPose(PoseMessage pose, String? anchorId) async {
    mainPanelSet = pose;
    mainPanelAnchor = anchorId;
  }

  @override
  Future<AnchorMessage?> getAnchor(String id) async => id == 'a1'
      ? AnchorMessage(
          id: 'a1',
          pose: PoseMessage(px: 1, py: 2, pz: 3, qx: 0, qy: 0, qz: 0, qw: 1),
          trackingState: TrackingStateMessage.stopped,
        )
      : null;

  @override
  Future<void> detachAnchor(String? id) async => detachedIds.add(id);

  HandSideMessage? handAsked;

  @override
  Future<HandMessage> getHand(HandSideMessage side) async {
    if (error != null) throw error!;
    handAsked = side;
    // Joint i sits at x = i cm; thumb tip (5) and index tip (10) are 5 cm apart.
    return HandMessage(
      side: side,
      trackingState: TrackingStateMessage.tracking,
      joints: [
        for (var i = 0; i < 26; i++) ...[i / 100, 0, 0, 0, 0, 0, 1],
      ],
    );
  }

  final List<String?> soundCalls = [];

  @override
  Future<int> loadSound(String? asset, String? path) async {
    if (error != null) throw error!;
    soundCalls.add('load ${asset ?? path}');
    return 7;
  }

  @override
  Future<SoundStreamMessage> playSound(
    int soundId,
    String? anchorId,
    double volume,
    bool loop,
  ) async {
    if (error != null) throw error!;
    soundCalls.add('play $soundId at $anchorId v$volume loop $loop');
    return SoundStreamMessage(streamId: 42, spatial: true);
  }

  @override
  Future<void> stopSound(int streamId) async =>
      soundCalls.add('stop $streamId');

  @override
  Future<void> unloadSound(int? soundId) async =>
      soundCalls.add('unload $soundId');

  @override
  Future<List<PlaneMessage>> getPlanes() async {
    if (error != null) throw error!;
    return [
      PlaneMessage(
        id: 'p1',
        type: PlaneTypeMessage.horizontalUp,
        label: PlaneLabelMessage.floor,
        centerPose: PoseMessage(
          px: 0,
          py: -1.5,
          pz: 0,
          qx: 0,
          qy: 0,
          qz: 0,
          qw: 1,
        ),
        width: 3,
        depth: 2,
        // Three corners and a stray number, which is ignored.
        polygon: [-1.5, -1, 1.5, -1, 1.5, 1, 9],
        trackingState: TrackingStateMessage.paused,
      ),
    ];
  }

  final List<String?> modelCalls = [];

  String _at(PoseMessage p) => '(${p.px}, ${p.py}, ${p.pz})';

  @override
  Future<int> loadModel(String? asset, String? path) async {
    if (error != null) throw error!;
    modelCalls.add('load ${asset ?? path}');
    return 3;
  }

  @override
  Future<ModelInstanceMessage> placeModel(
    int modelId,
    PoseMessage pose,
    String? anchorId,
    double scale,
  ) async {
    if (error != null) throw error!;
    modelCalls.add('place $modelId at $anchorId ${_at(pose)} x$scale');
    return ModelInstanceMessage(id: 'm1', width: 0.2, height: 0.4, depth: 0.6);
  }

  @override
  Future<void> moveModel(
    String instanceId,
    PoseMessage pose,
    double scale,
  ) async => modelCalls.add('move $instanceId ${_at(pose)} x$scale');

  @override
  Future<void> removeModel(String? instanceId) async =>
      modelCalls.add('remove $instanceId');

  @override
  Future<void> unloadModel(int? modelId) async =>
      modelCalls.add('unload $modelId');

  @override
  Future<void> setEnvironment(int? modelId) async =>
      modelCalls.add('environment $modelId');

  @override
  Future<void> setPassthroughOpacity(double? opacity) async =>
      modelCalls.add('passthrough $opacity');

  @override
  Future<double> getPassthroughOpacity() async => 0.5;

  @override
  Future<void> setPanelDepthTest(bool enabled) async =>
      modelCalls.add('depthTest $enabled');

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';
}
