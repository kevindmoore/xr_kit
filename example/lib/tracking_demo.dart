import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:xr_kit/xr_kit.dart';

import 'xr_demo.dart';

/// State for the Tracking tab: permissions, head pose, hands, anchors,
/// surfaces, spatial sound, 3D models and the environment.
///
/// Shares [XrDemo]'s controller and event log. Poses are polled; turn on
/// [following] to refresh the head and every anchor a few times a second.
class TrackingDemo extends ChangeNotifier {
  TrackingDemo(
    this.demo, {
    this.pollInterval = const Duration(milliseconds: 250),
  });

  final XrDemo demo;
  final Duration pollInterval;

  XrKit get xr => demo.xr;

  /// Last known grant state per permission; missing means not checked yet.
  Map<XrPermission, bool> get permissions => Map.unmodifiable(_permissions);
  final Map<XrPermission, bool> _permissions = {};

  /// Latest head pose, or null before the first read.
  XrTrackedPose? get head => _head;
  XrTrackedPose? _head;

  /// Latest reading per hand; missing before the first read.
  Map<XrHandSide, XrHand> get hands => Map.unmodifiable(_hands);
  final Map<XrHandSide, XrHand> _hands = {};

  /// Pinches seen since launch, counted when a pinch starts.
  int get pinches => _pinches;
  int _pinches = 0;

  /// Anchors from [anchorAhead], with their latest state, oldest first.
  List<XrAnchor> get anchors => List.unmodifiable(_anchors.values);
  final Map<String, XrAnchor> _anchors = {};

  /// Where each anchor was first placed, to show how far it has moved.
  final Map<String, XrPose> _placedAt = {};
  int _placed = 0;

  /// Last error, for inline display.
  String? get error => _error;
  String? _error;

  bool get following => _timer != null;
  Timer? _timer;
  bool _polling = false;

  /// Meters an anchor has moved since it was placed, as the device's map
  /// of the room is refined. Small values mean it stays put.
  double drift(XrAnchor anchor) =>
      _placedAt[anchor.id]?.position.distanceTo(anchor.pose.position) ?? 0;

  /// Meters from the head to [anchor], or null before a head read.
  double? distanceToHead(XrAnchor anchor) =>
      _head?.pose.position.distanceTo(anchor.pose.position);

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_modelSub?.cancel());
    super.dispose();
  }

  StreamSubscription<XrModelEvent>? _modelSub;

  /// Taps on cubes since launch.
  int get cubeTaps => _cubeTaps;
  int _cubeTaps = 0;

  /// A tapped cube turns 45 degrees; a moved one is remembered where the
  /// user left it, so later turns start from there.
  Future<void> _onModelEvent(XrModelEvent e) async {
    final instance = _models.keys
        .where((m) => m.id == e.instanceId)
        .firstOrNull;
    if (instance == null) return;
    switch (e.kind) {
      case XrModelEventKind.tap:
        _cubeTaps++;
        final turned = XrPose(e.pose.position, _turn(45) * e.pose.orientation);
        _models[instance] = turned;
        demo.log(XrEventKind.change, 'Cube tapped ($_cubeTaps)');
        await _run('Turn tapped cube', () => xr.moveModel(instance, turned));
      case XrModelEventKind.moveStart:
        break;
      case XrModelEventKind.moveEnd:
        _models[instance] = e.pose;
        demo.log(XrEventKind.change, 'Cube moved to ${e.pose.position}');
        notifyListeners();
    }
  }

  Future<void> refreshPermissions() => _run('Permissions', () async {
    for (final p in XrPermission.values) {
      _permissions[p] = await xr.hasPermission(p);
    }
  });

  Future<void> requestPermission(XrPermission p) =>
      _run('Permission ${p.name}', () async {
        final granted = await xr.requestPermission(p);
        _permissions[p] = granted;
        demo.log(
          granted ? XrEventKind.request : XrEventKind.error,
          'Permission ${p.name}: ${granted ? 'granted' : 'declined'}',
        );
      });

  Future<void> readHead() => _run('Head pose', () async {
    _head = await xr.headPose();
  });

  Future<void> readHands() => _run('Hands', _readHands);

  Future<void> _readHands() async {
    for (final side in XrHandSide.values) {
      final hand = await xr.hand(side);
      final previous = _hands[side];
      if (previous?.trackingState != hand.trackingState) {
        debugPrint('XRKIT hand ${side.name}: ${hand.trackingState.name}');
      }
      final was = previous?.isPinching() ?? false;
      if (!was && hand.isPinching()) {
        _pinches++;
        demo.log(XrEventKind.change, 'Pinch ${side.name} (#$_pinches)');
        debugPrint(
          'XRKIT pinch ${side.name} #$_pinches '
          '(${(hand.pinchDistance! * 1000).toStringAsFixed(0)} mm)',
        );
      }
      _hands[side] = hand;
    }
  }

  /// Places an anchor one meter along the gaze, with the marker upright.
  /// Anchors 1 m ahead and saves it on the device, to restore after the
  /// app restarts.
  Future<void> saveAnchorAhead() => anchorAhead(persist: true);

  /// Brings back every anchor saved on the device, after a restart.
  Future<void> restoreSavedAnchors() => _run('Restore anchors', () async {
    final ids = await xr.persistedAnchorIds();
    var back = 0;
    for (final saved in ids) {
      if (_anchors.values.any((a) => a.persistentId == saved)) continue;
      final anchor = await xr.restoreAnchor(saved);
      if (anchor == null) {
        demo.log(
          XrEventKind.change,
          'Saved anchor $saved: room not recognised',
        );
        continue;
      }
      back++;
      _anchors[anchor.id] = anchor;
      _labels[anchor.id] = 'Restored ${++_placed}';
      _placedAt[anchor.id] = anchor.pose;
    }
    demo.log(
      XrEventKind.change,
      'Restored $back of ${ids.length} saved anchors',
    );
  });

  /// Deletes every anchor saved on the device.
  Future<void> forgetSavedAnchors() => _run('Forget saved anchors', () async {
    for (final saved in await xr.persistedAnchorIds()) {
      await xr.unpersistAnchor(saved);
    }
    demo.log(XrEventKind.change, 'Saved anchors deleted');
  });

  Future<void> anchorAhead({bool persist = false}) => _run('Anchor', () async {
    final head = await xr.headPose();
    _head = head;
    if (head.trackingState != XrTrackingState.tracking) {
      // A paused or stopped pose is stale, so an anchor would land in the
      // wrong place.
      throw XrException(
        XrErrorCode.unsupported,
        'Head is ${head.trackingState.name}; try again in a moment.',
      );
    }
    // 1 m along the gaze, so looking up or down places it there too. The
    // orientation keeps only the heading so the marker stands upright
    // instead of tilting with the head.
    final label = 'Anchor ${++_placed}';
    final anchor = await xr.createAnchor(
      XrPose(
        head.pose.transformPoint(const XrVector3(0, 0, -1)),
        XrQuaternion.axisAngle(
          const XrVector3(0, 1, 0),
          head.pose.orientation.yawDegrees * math.pi / 180,
        ),
      ),
      label: label,
      persist: persist,
    );
    _anchors[anchor.id] = anchor;
    _labels[anchor.id] = label;
    _placedAt[anchor.id] = anchor.pose;
    demo.log(XrEventKind.request, 'Anchor placed: $anchor');
  });

  Future<void> refreshAnchors() => _run('Anchors', _refreshAnchors);

  Future<void> _refreshAnchors() async {
    for (final id in _anchors.keys.toList()) {
      final latest = await xr.anchor(id);
      if (latest == null) {
        _anchors.remove(id);
        _placedAt.remove(id);
        _loops.removeWhere((s) => s.anchorId == id);
        _removePlacedAt(id);
        demo.log(XrEventKind.change, 'Anchor $id is gone (session ended)');
      } else {
        _anchors[id] = latest;
      }
    }
  }

  Future<void> detachAll() => _run('Detach anchors', () async {
    await xr.detachAnchor();
    _anchors.clear();
    _placedAt.clear();
    _labels.clear();
    // Detaching stops the sounds playing at the anchors and removes the
    // models placed at them.
    _loops.removeWhere((s) => s.anchorId != null);
    _removePlacedAt(null);
  });

  /// "Anchor N" for an anchor id, or "main panel" for null.
  String anchorName(String? id) =>
      id == null ? 'main panel' : (_labels[id] ?? 'a detached anchor');
  final Map<String, String> _labels = {};

  /// The sample chime, loaded on first play.
  XrSound? _chime;

  /// The most recent sound started, or null before the first.
  XrSoundStream? get lastSound => _lastSound;
  XrSoundStream? _lastSound;

  /// Looping sounds still playing.
  List<XrSoundStream> get loops => List.unmodifiable(_loops);
  final List<XrSoundStream> _loops = [];

  static const chimeAsset = 'assets/chime.wav';

  /// Plays the chime at anchor [anchorId], or at the main panel when null.
  Future<void> playChime({String? anchorId, bool loop = false}) =>
      _run('Sound', () async {
        XrSoundStream stream;
        try {
          _chime ??= await xr.loadSound(asset: chimeAsset);
          stream = await xr.playSound(_chime!, anchorId: anchorId, loop: loop);
        } on XrException catch (e) {
          // Sounds don't outlive the XR session; reload once and retry.
          if (e.code != XrErrorCode.notFound || anchorId != null) rethrow;
          _chime = await xr.loadSound(asset: chimeAsset);
          stream = await xr.playSound(_chime!, loop: loop);
        }
        _lastSound = stream;
        if (loop) _loops.add(stream);
        final where = anchorName(anchorId);
        demo.log(
          XrEventKind.request,
          'Chime at $where (${stream.spatial ? 'spatial' : 'stereo'}'
          '${loop ? ', looping' : ''})',
        );
        debugPrint('XRKIT sound: $stream');
      });

  Future<void> stopSounds() => _run('Stop sounds', () async {
    for (final s in _loops) {
      await xr.stopSound(s);
    }
    _loops.clear();
  });

  /// Surfaces from the last [findSurfaces], largest first.
  List<XrPlane> get surfaces => List.unmodifiable(_surfaces);
  List<XrPlane> _surfaces = [];

  Future<void> findSurfaces() => _run('Surfaces', () async {
    final found = await xr.planes();
    _surfaces = [...found]..sort((a, b) => b.area.compareTo(a.area));
    demo.log(XrEventKind.change, 'Surfaces: ${_surfaces.length} found');
    for (final p in _surfaces) {
      debugPrint('XRKIT plane: $p');
    }
  });

  /// The surface to put things on: the largest table, else the largest
  /// upward-facing surface, else null.
  XrPlane? get standSurface {
    final up = _surfaces.where((p) => p.type == XrPlaneType.horizontalUp);
    return up.where((p) => p.label == XrPlaneLabel.table).firstOrNull ??
        up.firstOrNull;
  }

  /// Anchors at the center of [standSurface] and stands the cube on it.
  Future<void> cubeOnSurface() => _run('Cube on surface', () async {
    final surface = standSurface;
    if (surface == null) {
      throw const XrException(
        XrErrorCode.notFound,
        'No upward-facing surface yet. Find surfaces, looking at a table or '
        'the floor.',
      );
    }
    final anchor = await xr.createAnchor(surface.centerPose);
    final name = 'On ${surface.label.name} ${++_placed}';
    _anchors[anchor.id] = anchor;
    _labels[anchor.id] = name;
    _placedAt[anchor.id] = anchor.pose;
    // The plane's +y is its normal; the cube is 20 cm, so its center sits
    // 10 cm up.
    final pose = XrPose(const XrVector3(0, 0.1, 0), _turn(30));
    final placed = await _placeCube(pose, anchor.id);
    _models[placed] = pose;
    demo.log(XrEventKind.request, 'Cube placed ${name.toLowerCase()}');
  });

  /// Where the last [cubeWhereLooking] ray landed, or null.
  XrHit? get lastHit => _lastHit;
  XrHit? _lastHit;

  /// Casts a ray along the gaze and stands the cube where it meets a real
  /// surface.
  Future<void> cubeWhereLooking() => _run('Hit test', () async {
    final head = await xr.headPose();
    _head = head;
    final hits = await xr.hitTest(head.pose.position, head.pose.forward);
    if (hits.isEmpty) {
      _lastHit = null;
      throw const XrException(
        XrErrorCode.notFound,
        'Nothing hit. Look at a table or the floor for a moment, then try '
        'again.',
      );
    }
    final hit = _lastHit = hits.first;
    final surface = _surfaces.where((p) => p.id == hit.planeId).firstOrNull;
    final anchor = await xr.createAnchor(hit.pose);
    final name = 'Hit ${surface?.label.name ?? 'surface'} ${++_placed}';
    _anchors[anchor.id] = anchor;
    _labels[anchor.id] = name;
    _placedAt[anchor.id] = anchor.pose;
    final pose = XrPose(const XrVector3(0, 0.1, 0), _turn(30));
    final placed = await _placeCube(pose, anchor.id);
    _models[placed] = pose;
    demo.log(
      XrEventKind.request,
      'Cube placed where you look, ${hit.distance.toStringAsFixed(2)} m away',
    );
    debugPrint('XRKIT hit: $hit of ${hits.length}');
  });

  /// The sample cube, loaded on first placement.
  XrModel? _cube;

  /// Models placed and not removed, oldest first.
  List<XrModelInstance> get models => List.unmodifiable(_models.keys);
  final Map<XrModelInstance, XrPose> _models = {};

  /// The app's panel depth-test choice, or null while xr_kit decides.
  bool? get panelDepthTest => _panelDepthTest;
  bool? _panelDepthTest;

  static const cubeAsset = 'assets/cube.glb';

  /// Places the cube 1 m along the gaze, or 30 cm above the newest anchor
  /// with [atAnchor]. Turned 30 degrees so two faces show.
  Future<void> placeCube({bool atAnchor = false}) => _run('Model', () async {
    final XrModelInstance placed;
    final XrPose pose;
    if (atAnchor) {
      if (_anchors.isEmpty) {
        throw const XrException(XrErrorCode.notFound, 'Place an anchor first.');
      }
      pose = XrPose(const XrVector3(0, 0.3, 0), _turn(30));
      placed = await _placeCube(pose, _anchors.keys.last);
    } else {
      final head = await xr.headPose();
      _head = head;
      pose = XrPose(
        head.pose.transformPoint(const XrVector3(0, 0, -1)),
        _turn(head.pose.orientation.yawDegrees + 30),
      );
      placed = await _placeCube(pose, null);
    }
    _models[placed] = pose;
    final where = placed.anchorId == null
        ? '1 m ahead'
        : 'above ${anchorName(placed.anchorId)}';
    final s = placed.size;
    demo.log(
      XrEventKind.request,
      'Cube placed $where (${s.x.toStringAsFixed(2)} x '
      '${s.y.toStringAsFixed(2)} x ${s.z.toStringAsFixed(2)} m)',
    );
    debugPrint('XRKIT model: $placed size ${placed.size}');
  });

  Future<XrModelInstance> _placeCube(XrPose pose, String? anchorId) async {
    XrModelInstance placed;
    try {
      _cube ??= await xr.loadModel(asset: cubeAsset);
      placed = await xr.placeModel(_cube!, pose, anchorId: anchorId);
    } on XrException catch (e) {
      // Models don't outlive the XR session; reload once and retry.
      if (e.code != XrErrorCode.notFound || anchorId != null) rethrow;
      _cube = await xr.loadModel(asset: cubeAsset);
      placed = await xr.placeModel(_cube!, pose);
    }
    // Cubes can be grabbed and moved, and turn when tapped.
    _modelSub ??= xr.modelEvents.listen(_onModelEvent);
    try {
      await xr.setModelInteraction(placed);
    } on XrException catch (e) {
      demo.log(XrEventKind.error, 'Cube input: ${e.code.name} (${e.message})');
    }
    return placed;
  }

  /// QR codes from the last [findQrCodes].
  List<XrQrCode> get qrCodes => List.unmodifiable(_qrCodes);
  List<XrQrCode> _qrCodes = [];

  Future<void> findQrCodes() => _run('QR codes', () async {
    _qrCodes = await xr.qrCodes();
    demo.log(XrEventKind.change, 'QR codes: ${_qrCodes.length} in view');
    for (final c in _qrCodes) {
      debugPrint('XRKIT qr: $c');
    }
  });

  /// Anchors at the first QR code and stands the cube on it.
  Future<void> cubeOnQrCode() => _run('Cube on QR code', () async {
    final code = _qrCodes.firstOrNull;
    if (code == null) {
      throw const XrException(
        XrErrorCode.notFound,
        'No QR code yet. Look at one and find QR codes.',
      );
    }
    final anchor = await xr.createAnchor(code.centerPose);
    final name = 'QR ${++_placed}';
    _anchors[anchor.id] = anchor;
    _labels[anchor.id] = name;
    _placedAt[anchor.id] = anchor.pose;
    // +y points out of the code; the cube is 20 cm.
    final pose = XrPose(const XrVector3(0, 0.1, 0), _turn(30));
    final placed = await _placeCube(pose, anchor.id);
    _models[placed] = pose;
    demo.log(XrEventKind.request, 'Cube placed on QR code "${code.data}"');
  });

  /// Turns every placed model a further 45 degrees about its vertical axis.
  Future<void> turnModels() => _run('Turn models', () async {
    for (final entry in _models.entries.toList()) {
      final pose = entry.value;
      final turned = XrPose(pose.position, _turn(45) * pose.orientation);
      await xr.moveModel(entry.key, turned);
      _models[entry.key] = turned;
    }
  });

  Future<void> removeModels() => _run('Remove models', () async {
    await xr.removeModel();
    _models.clear();
  });

  /// The sample room, loaded when first shown.
  XrModel? _room;

  /// Whether the sample room is the environment.
  bool get roomShown => _roomShown;
  bool _roomShown = false;

  static const roomAsset = 'assets/room.glb';

  /// The app's passthrough request, or null for no preference.
  double? get passthroughRequest => _passthroughRequest;
  double? _passthroughRequest;

  /// What the system last reported, or null before the first read.
  double? get passthrough => _passthrough;
  double? _passthrough;

  /// Shows the sample room around you, or restores the default.
  Future<void> showRoom(bool on) => _run('Environment', () async {
    if (on) {
      try {
        _room ??= await xr.loadModel(asset: roomAsset);
        await xr.setEnvironment(_room);
      } on XrException catch (e) {
        if (e.code != XrErrorCode.notFound) rethrow;
        _room = await xr.loadModel(asset: roomAsset);
        await xr.setEnvironment(_room);
      }
    } else {
      await xr.setEnvironment(null);
    }
    _roomShown = on;
    demo.log(XrEventKind.request, 'Environment: ${on ? 'room' : 'default'}');
  });

  /// Requests passthrough [opacity] (null for no preference), then reads
  /// back what the system chose.
  Future<void> setPassthrough(double? opacity) => _run('Passthrough', () async {
    await xr.setPassthroughOpacity(opacity);
    _passthroughRequest = opacity;
    // The system applies it asynchronously.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _passthrough = await xr.passthroughOpacity();
    demo.log(
      XrEventKind.request,
      'Passthrough ${opacity ?? 'default'} requested, now $_passthrough',
    );
    debugPrint('XRKIT passthrough: asked $opacity, now $_passthrough');
  });

  /// Sets panel depth testing, replacing xr_kit's marker default.
  Future<void> setPanelDepthTest(bool enabled) =>
      _run('Panel depth test', () async {
        await xr.setPanelDepthTest(enabled);
        _panelDepthTest = enabled;
        demo.log(
          XrEventKind.request,
          'Panel depth testing ${enabled ? 'on' : 'off'}',
        );
      });

  void _removePlacedAt(String? anchorId) => _models.removeWhere(
    (m, _) =>
        m.anchorId != null && (anchorId == null || m.anchorId == anchorId),
  );

  static XrQuaternion _turn(double degrees) =>
      XrQuaternion.axisAngle(const XrVector3(0, 1, 0), degrees * math.pi / 180);

  set following(bool on) {
    if (on == following) return;
    _timer?.cancel();
    _timer = on ? Timer.periodic(pollInterval, (_) => _poll()) : null;
    notifyListeners();
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      _head = await xr.headPose();
      await _refreshAnchors();
      if (_permissions[XrPermission.handTracking] ?? false) await _readHands();
      _error = null;
    } on XrException catch (e) {
      // Stop rather than repeat the same error several times a second.
      _error = 'Follow stopped: ${e.code.name} (${e.message})';
      demo.log(XrEventKind.error, _error!);
      debugPrint('XRKIT tracking: $_error');
      following = false;
    } finally {
      _polling = false;
      notifyListeners();
    }
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    _error = null;
    try {
      await action();
    } on XrException catch (e) {
      _error =
          '$label failed: ${e.code.name}'
          '${e.message == null ? '' : ' (${e.message})'}';
      demo.log(XrEventKind.error, _error!);
      debugPrint('XRKIT tracking: $_error');
    }
    notifyListeners();
  }
}
