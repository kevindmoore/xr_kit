/// Fake xr_kit backend for tests. Not for production code.
///
/// Import with `package:xr_kit/testing/fake_xr_kit_platform.dart`.
library;

import 'dart:async';

import '../src/hand.dart';
import '../src/model.dart';
import '../src/plane.dart';
import '../src/pose.dart';
import '../src/qr_code.dart';
import '../src/sound.dart';
import '../src/types.dart';
import '../xr_kit_platform_interface.dart';

/// In-memory [XrKitPlatform] for widget and unit tests.
///
/// ```dart
/// final fake = FakeXrKitPlatform.headset();
/// final xr = XrKit(platform: fake);
/// await xr.requestFullSpace();
/// expect(fake.current.spaceMode, XrSpaceMode.full);
/// ```
class FakeXrKitPlatform extends XrKitPlatform {
  FakeXrKitPlatform({XrCapabilities? initial})
    : current = initial ?? phoneCapabilities;

  /// A device in Home Space that can switch spaces.
  FakeXrKitPlatform.headset() : current = headsetCapabilities;

  static const XrCapabilities phoneCapabilities = XrCapabilities(
    spatialApiSupported: false,
    spatialApiVersion: 0,
    openXrSupported: false,
    openXrVersion: 0,
    activityAttached: true,
    spaceMode: XrSpaceMode.unavailable,
    canRequestFullSpace: false,
    canRequestHomeSpace: false,
    sdkInt: 34,
    deviceModel: 'Fake phone',
  );

  static const XrCapabilities headsetCapabilities = XrCapabilities(
    spatialApiSupported: true,
    spatialApiVersion: 1,
    openXrSupported: true,
    openXrVersion: 1,
    activityAttached: true,
    spaceMode: XrSpaceMode.home,
    canRequestFullSpace: true,
    canRequestHomeSpace: false,
    sdkInt: 34,
    deviceModel: 'Fake headset',
  );

  XrCapabilities current;

  /// When set, the next request throws this instead of changing mode.
  XrException? nextError;

  /// Requests received, in order: 'full' or 'home'.
  final List<String> requests = <String>[];

  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();

  @override
  Future<XrCapabilities> capabilities() async => current;

  @override
  Stream<XrCapabilities> get capabilityChanges => _changes.stream;

  @override
  Future<void> requestFullSpace() async {
    requests.add('full');
    _throwPending();
    _require(current.canRequestFullSpace);
    emit(
      current.copyWith(
        spaceMode: XrSpaceMode.full,
        canRequestFullSpace: false,
        canRequestHomeSpace: true,
      ),
    );
  }

  /// Open experimental panels by id, in the order they were opened.
  final Map<String, XrExperimentalPanel> experimentalPanels = {};

  /// The most recently opened experimental panel still open, or null.
  XrExperimentalPanel? get experimentalPanel =>
      experimentalPanels.isEmpty ? null : experimentalPanels.values.last;

  /// Where each open panel is, relative to the main panel; set an entry to
  /// play the user moving that panel. Panels opened without a pose have none.
  final Map<String, XrPose> panelPoses = {};

  /// Where each closed panel was when it closed, as the host remembers it.
  final Map<String, XrPose> lastPanelPoses = {};

  @override
  Future<XrPose?> experimentalPanelPose(String id) async {
    requests.add('panelPose');
    if (!experimentalPanels.containsKey(id)) return lastPanelPoses[id];
    return panelPoses[id] ?? XrPose.identity;
  }

  @override
  Future<void> forgetExperimentalPanelPose({String? id}) async {
    requests.add('forgetPanelPose');
    if (id == null) {
      lastPanelPoses.clear();
    } else {
      lastPanelPoses.remove(id);
    }
  }

  /// What [displayBlendMode] reports.
  XrDisplayBlendMode blendMode = XrDisplayBlendMode.additive;

  @override
  Future<XrDisplayBlendMode> displayBlendMode() async {
    if (!current.spatialApiSupported) return XrDisplayBlendMode.noDisplay;
    return blendMode;
  }

  /// Remembers where the open panel [id] is before it goes away.
  void _rememberPanel(String id) {
    if (experimentalPanels.containsKey(id)) {
      lastPanelPoses[id] = panelPoses[id] ?? XrPose.identity;
    }
  }

  /// Ids of panels opened with `pinToSurfaces`.
  final Set<String> pinnedPanels = {};

  /// Entrypoint passed to the last [openExperimentalPanel] call.
  String? experimentalEntrypoint;

  /// Library URI passed to the last [openExperimentalPanel] call.
  String? experimentalLibraryUri;

  @override
  Future<XrExperimentalPanel> openExperimentalPanel({
    required String id,
    required String entrypoint,
    String? libraryUri,
    required XrPanelRenderMode renderMode,
    required XrPanelPlacement placement,
    required int widthPx,
    required int heightPx,
    XrPose? pose,
    bool restoreLastPose = true,
    bool pinToSurfaces = false,
    XrPanelParent parent = XrPanelParent.mainPanel,
    String? anchorId,
  }) async {
    requests.add('openPanel');
    _throwPending();
    _require(current.spaceMode == XrSpaceMode.full);
    if (anchorId != null && !anchors.containsKey(anchorId)) {
      throw XrException(XrErrorCode.notFound, 'No anchor "$anchorId".');
    }
    _rememberPanel(id);
    experimentalPanels.remove(id);
    _require(experimentalPanels.length < kXrMaxExperimentalPanels);
    if (pinToSurfaces) {
      _requirePermission(XrPermission.sceneUnderstanding);
      pinnedPanels.add(id);
    } else {
      pinnedPanels.remove(id);
    }
    experimentalEntrypoint = entrypoint;
    experimentalLibraryUri = libraryUri;
    final start = pose ?? (restoreLastPose ? lastPanelPoses[id] : null);
    if (start != null) {
      panelPoses[id] = start;
    } else {
      panelPoses.remove(id);
    }
    return experimentalPanels[id] = XrExperimentalPanel(
      id: id,
      startup: const Duration(milliseconds: 1),
      widthPx: widthPx,
      heightPx: heightPx,
      renderMode: renderMode,
      placement: placement,
      parent: parent,
      anchorId: anchorId,
    );
  }

  @override
  Future<void> closeExperimentalPanel({String? id}) async {
    requests.add('closePanel');
    for (final key in id == null ? [...experimentalPanels.keys] : [id]) {
      _rememberPanel(key);
    }
    if (id == null) {
      experimentalPanels.clear();
      panelPoses.clear();
    } else {
      experimentalPanels.remove(id);
      panelPoses.remove(id);
    }
  }

  @override
  Future<void> requestHomeSpace() async {
    requests.add('home');
    _throwPending();
    _require(current.canRequestHomeSpace);
    experimentalPanels.keys.forEach(_rememberPanel);
    experimentalPanels.clear();
    emit(
      current.copyWith(
        spaceMode: XrSpaceMode.home,
        canRequestFullSpace: true,
        canRequestHomeSpace: false,
      ),
    );
  }

  /// Permissions currently granted.
  final Set<XrPermission> grantedPermissions = {};

  /// Whether [requestPermission] grants (true) or the user declines.
  bool grantOnRequest = true;

  /// Pose returned by [headPose]. Tests move the head by setting it.
  XrTrackedPose head = const XrTrackedPose(
    XrPose(XrVector3(0, 1.6, 0)),
    XrTrackingState.tracking,
  );

  /// Hands returned by [hand]. Untracked until a test sets one.
  final Map<XrHandSide, XrHand> hands = {
    for (final s in XrHandSide.values)
      s: XrHand(side: s, trackingState: XrTrackingState.stopped),
  };

  @override
  Future<XrHand> hand(XrHandSide side) async {
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.handTracking);
    return hands[side]!;
  }

  /// Open anchors by id. Tests can replace an entry to simulate drift.
  final Map<String, XrAnchor> anchors = {};

  /// Marker label per anchor id, for anchors created with one.
  final Map<String, String> anchorLabels = {};
  int _anchorCount = 0;

  @override
  Future<bool> hasPermission(XrPermission permission) async =>
      grantedPermissions.contains(permission);

  @override
  Future<bool> requestPermission(XrPermission permission) async {
    requests.add('permission:${permission.name}');
    _throwPending();
    if (grantOnRequest) grantedPermissions.add(permission);
    return grantedPermissions.contains(permission);
  }

  @override
  Future<XrTrackedPose> headPose() async {
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.headTracking);
    return head;
  }

  @override
  Future<XrAnchor> createAnchor(
    XrPose pose, {
    String? label,
    bool persist = false,
  }) async {
    requests.add('createAnchor');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.sceneUnderstanding);
    final id = 'anchor-${++_anchorCount}';
    if (label != null) anchorLabels[id] = label;
    String? saved;
    if (persist) {
      saved = 'saved-${++_savedCount}';
      persistedAnchors[saved] = pose;
    }
    return anchors[id] = XrAnchor(
      id: id,
      pose: pose,
      trackingState: XrTrackingState.tracking,
      persistentId: saved,
    );
  }

  /// Anchors saved on the "device", by persistent id, with the pose they
  /// come back at. Survives [simulateRestart].
  final Map<String, XrPose> persistedAnchors = {};
  int _savedCount = 0;

  /// Whether [restoreAnchor] finds the room; false plays an unrecognised
  /// room (it returns null).
  bool recognisesRoom = true;

  /// Plays the app restarting: live anchors, panels and models go; saved
  /// anchors stay.
  void simulateRestart() {
    anchors.clear();
    anchorLabels.clear();
    experimentalPanels.clear();
    panelPoses.clear();
    placedModels.clear();
    mainPanel = XrPose.identity;
  }

  @override
  Future<XrAnchor?> restoreAnchor(
    String persistentId, {
    required Duration timeout,
  }) async {
    requests.add('restoreAnchor');
    _throwPending();
    _requirePermission(XrPermission.sceneUnderstanding);
    final pose = persistedAnchors[persistentId];
    if (pose == null || !recognisesRoom) return null;
    final id = 'anchor-${++_anchorCount}';
    return anchors[id] = XrAnchor(
      id: id,
      pose: pose,
      trackingState: XrTrackingState.tracking,
      persistentId: persistentId,
    );
  }

  @override
  Future<void> unpersistAnchor(String persistentId) async {
    requests.add('unpersistAnchor');
    if (persistedAnchors.remove(persistentId) == null) {
      throw XrException(XrErrorCode.notFound, 'No saved anchor.');
    }
  }

  @override
  Future<List<String>> persistedAnchorIds() async {
    _requirePermission(XrPermission.sceneUnderstanding);
    return persistedAnchors.keys.toList();
  }

  /// The main panel's pose in perception space.
  XrPose mainPanel = XrPose.identity;

  @override
  Future<XrPose> mainPanelPose({String? anchorId}) async {
    _throwPending();
    if (anchorId == null) return mainPanel;
    return _anchorPose(anchorId).inverse.compose(mainPanel);
  }

  @override
  Future<void> setMainPanelPose(XrPose pose, {String? anchorId}) async {
    requests.add('setMainPanelPose');
    _throwPending();
    mainPanel = anchorId == null ? pose : _anchorPose(anchorId).compose(pose);
  }

  XrPose _anchorPose(String id) {
    final a = anchors[id];
    if (a == null) throw XrException(XrErrorCode.notFound, 'No anchor "$id".');
    return a.pose;
  }

  @override
  Future<XrAnchor?> anchor(String id) async => anchors[id];

  @override
  Future<void> detachAnchor({String? id}) async {
    requests.add('detachAnchor');
    // Panels attached to the anchor close with it, as on the host.
    experimentalPanels.removeWhere(
      (_, p) => p.anchorId != null && (id == null || p.anchorId == id),
    );
    if (id == null) {
      anchors.clear();
      anchorLabels.clear();
    } else {
      anchors.remove(id);
      anchorLabels.remove(id);
    }
    playing.removeWhere(
      (_, s) => s.anchorId != null && (id == null || s.anchorId == id),
    );
    placedModels.removeWhere(
      (_, m) => m.anchorId != null && (id == null || m.anchorId == id),
    );
  }

  /// Sources that [loadSound] accepts (asset keys or file paths). Anything
  /// else fails with [XrErrorCode.notFound].
  final Set<String> soundSources = {'assets/chime.wav'};

  /// Whether played sounds report themselves as spatial.
  bool spatialAudio = true;

  /// Loaded sounds by id.
  final Map<int, XrSound> sounds = {};

  /// Streams started and not yet stopped, by id. Detaching an anchor
  /// removes the streams playing at it, as the host does.
  final Map<int, XrSoundStream> playing = {};

  /// Volume of each started stream, by id.
  final Map<int, double> volumes = {};

  int _soundCount = 0;
  int _streamCount = 0;

  @override
  Future<XrSound> loadSound({String? asset, String? path}) async {
    requests.add('loadSound');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    final source = asset ?? path!;
    if (!soundSources.contains(source)) {
      throw XrException(XrErrorCode.notFound, 'No asset "$source".');
    }
    final id = ++_soundCount;
    return sounds[id] = XrSound(id, source);
  }

  @override
  Future<XrSoundStream> playSound(
    XrSound sound, {
    String? anchorId,
    required double volume,
    required bool loop,
  }) async {
    requests.add('playSound');
    _throwPending();
    if (!sounds.containsKey(sound.id)) {
      throw XrException(XrErrorCode.notFound, '$sound is not loaded.');
    }
    if (anchorId != null && !anchors.containsKey(anchorId)) {
      throw XrException(XrErrorCode.notFound, 'No anchor "$anchorId".');
    }
    final id = ++_streamCount;
    volumes[id] = volume;
    return playing[id] = XrSoundStream(
      id: id,
      spatial: spatialAudio,
      anchorId: anchorId,
    );
  }

  @override
  Future<void> stopSound(XrSoundStream stream) async {
    requests.add('stopSound');
    playing.remove(stream.id);
  }

  @override
  Future<void> unloadSound([XrSound? sound]) async {
    requests.add('unloadSound');
    if (sound == null) {
      sounds.clear();
    } else {
      sounds.remove(sound.id);
    }
  }

  /// Surfaces returned by [planes]. Tests add or replace entries.
  final List<XrPlane> detectedPlanes = [];

  @override
  Future<List<XrPlane>> planes() async {
    requests.add('planes');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.sceneUnderstanding);
    return List.unmodifiable(detectedPlanes);
  }

  /// Hits [hitTest] returns. When null (the default), it intersects the
  /// ray with [detectedPlanes], treating each as an unbounded surface
  /// within its width and depth.
  List<XrHit>? hits;

  @override
  Future<List<XrHit>> hitTest(XrVector3 origin, XrVector3 direction) async {
    requests.add('hitTest');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.sceneUnderstanding);
    if (hits != null) return List.unmodifiable(hits!);
    final dir = direction * (1 / direction.length);
    final found = <XrHit>[];
    for (final plane in detectedPlanes) {
      final local = plane.centerPose.inverse;
      final o = local.transformPoint(origin);
      final d = local.orientation.rotate(dir);
      if (d.y.abs() < 1e-9) continue;
      final t = -o.y / d.y;
      if (t < 0) continue;
      final p = o + d * t;
      if (p.x.abs() > plane.width / 2 || p.z.abs() > plane.depth / 2) continue;
      found.add(
        XrHit(
          pose: XrPose(origin + dir * t, plane.centerPose.orientation),
          distance: t,
          planeId: plane.id,
        ),
      );
    }
    found.sort((a, b) => a.distance.compareTo(b.distance));
    return found;
  }

  /// Model sources that [loadModel] accepts. Anything else fails with
  /// [XrErrorCode.notFound].
  final Set<String> modelSources = {'assets/cube.glb'};

  /// Size every placed model reports.
  XrVector3 modelSize = const XrVector3(0.2, 0.2, 0.2);

  /// Loaded models by id.
  final Map<int, XrModel> models = {};

  /// Placed models by instance id. Detaching an anchor removes the models
  /// placed at it, as the host does.
  final Map<String, XrModelInstance> placedModels = {};

  /// Latest pose and scale of each placed model, by instance id.
  final Map<String, (XrPose, double)> modelPoses = {};

  /// The last [setPanelDepthTest] value, or null when never called.
  bool? panelDepthTest;

  int _modelCount = 0;
  int _instanceCount = 0;

  @override
  Future<XrModel> loadModel({String? asset, String? path}) async {
    requests.add('loadModel');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    final source = asset ?? path!;
    if (!modelSources.contains(source)) {
      throw XrException(XrErrorCode.notFound, 'No asset "$source".');
    }
    final id = ++_modelCount;
    return models[id] = XrModel(id, source);
  }

  @override
  Future<XrModelInstance> placeModel(
    XrModel model,
    XrPose pose, {
    String? anchorId,
    required double scale,
  }) async {
    requests.add('placeModel');
    _throwPending();
    if (!models.containsKey(model.id)) {
      throw XrException(XrErrorCode.notFound, '$model is not loaded.');
    }
    if (anchorId != null && !anchors.containsKey(anchorId)) {
      throw XrException(XrErrorCode.notFound, 'No anchor "$anchorId".');
    }
    _require(current.spaceMode == XrSpaceMode.full);
    final id = 'model-${++_instanceCount}';
    modelPoses[id] = (pose, scale);
    return placedModels[id] = XrModelInstance(
      id: id,
      model: model,
      size: modelSize,
      anchorId: anchorId,
    );
  }

  @override
  Future<void> moveModel(
    XrModelInstance instance,
    XrPose pose, {
    required double scale,
  }) async {
    requests.add('moveModel');
    _throwPending();
    if (!placedModels.containsKey(instance.id)) {
      throw XrException(XrErrorCode.notFound, 'No placed model.');
    }
    modelPoses[instance.id] = (pose, scale);
  }

  /// (movable, tappable) per interactive model id.
  final Map<String, (bool, bool)> modelInteraction = {};

  final StreamController<XrModelEvent> _modelEvents =
      StreamController<XrModelEvent>.broadcast();

  @override
  Stream<XrModelEvent> get modelEvents => _modelEvents.stream;

  @override
  Future<void> setModelInteraction(
    XrModelInstance instance, {
    required bool movable,
    required bool tappable,
  }) async {
    requests.add('setModelInteraction');
    _throwPending();
    if (!placedModels.containsKey(instance.id)) {
      throw XrException(XrErrorCode.notFound, 'No placed model.');
    }
    if (movable || tappable) {
      modelInteraction[instance.id] = (movable, tappable);
    } else {
      modelInteraction.remove(instance.id);
    }
  }

  /// Plays the user tapping model [instanceId], as the host would report
  /// it. Ignored unless the model is tappable.
  void tapModel(String instanceId) {
    if (modelInteraction[instanceId]?.$2 != true) return;
    _modelEvents.add(
      XrModelEvent(
        instanceId: instanceId,
        kind: XrModelEventKind.tap,
        pose: modelPoses[instanceId]!.$1,
      ),
    );
  }

  /// Plays the user dragging model [instanceId] to [pose]. Ignored unless
  /// the model is movable.
  void dragModel(String instanceId, XrPose pose) {
    if (modelInteraction[instanceId]?.$1 != true) return;
    final from = modelPoses[instanceId]!;
    _modelEvents.add(
      XrModelEvent(
        instanceId: instanceId,
        kind: XrModelEventKind.moveStart,
        pose: from.$1,
      ),
    );
    modelPoses[instanceId] = (pose, from.$2);
    _modelEvents.add(
      XrModelEvent(
        instanceId: instanceId,
        kind: XrModelEventKind.moveEnd,
        pose: pose,
      ),
    );
  }

  /// Codes returned by [qrCodes]. Tests add or replace entries.
  final List<XrQrCode> visibleQrCodes = [];

  @override
  Future<List<XrQrCode>> qrCodes() async {
    requests.add('qrCodes');
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    _requirePermission(XrPermission.sceneUnderstanding);
    return List.unmodifiable(visibleQrCodes);
  }

  @override
  Future<void> removeModel([XrModelInstance? instance]) async {
    requests.add('removeModel');
    if (instance == null) {
      modelInteraction.clear();
      placedModels.clear();
    } else {
      placedModels.remove(instance.id);
    }
  }

  @override
  Future<void> unloadModel([XrModel? model]) async {
    requests.add('unloadModel');
    if (model == null) {
      models.clear();
      placedModels.clear();
      environment = null;
    } else {
      models.remove(model.id);
      placedModels.removeWhere((_, m) => m.model.id == model.id);
      if (environment?.id == model.id) environment = null;
    }
  }

  /// The model shown as the environment, or null for the system default.
  XrModel? environment;

  /// Passthrough opacity the fake reports. [setPassthroughOpacity] sets it,
  /// and null restores 1.
  double currentPassthrough = 1;

  @override
  Future<void> setEnvironment(XrModel? model) async {
    requests.add('environment:${model?.id}');
    _throwPending();
    if (model != null) {
      if (!models.containsKey(model.id)) {
        throw XrException(XrErrorCode.notFound, '$model is not loaded.');
      }
      _require(current.spaceMode == XrSpaceMode.full);
    }
    environment = model;
  }

  @override
  Future<void> setPassthroughOpacity(double? opacity) async {
    requests.add('passthrough:$opacity');
    _throwPending();
    if (opacity != null) _require(current.spaceMode == XrSpaceMode.full);
    currentPassthrough = opacity ?? 1;
  }

  @override
  Future<double> passthroughOpacity() async {
    _throwPending();
    _require(current.spaceMode != XrSpaceMode.unknown);
    return currentPassthrough;
  }

  @override
  Future<void> setPanelDepthTest(bool enabled) async {
    requests.add('panelDepthTest:$enabled');
    _throwPending();
    panelDepthTest = enabled;
  }

  void _requirePermission(XrPermission permission) {
    if (!grantedPermissions.contains(permission)) {
      throw XrException(
        XrErrorCode.permissionDenied,
        '${permission.name} is not granted.',
      );
    }
  }

  /// Simulates a host-side change, such as the Activity detaching.
  void emit(XrCapabilities caps) {
    current = caps;
    _changes.add(caps);
  }

  void _throwPending() {
    final error = nextError;
    if (error == null) return;
    nextError = null;
    throw error;
  }

  void _require(bool allowed) {
    if (!current.spatialApiSupported) {
      throw const XrException(XrErrorCode.unsupported, 'Not an XR device.');
    }
    if (!current.activityAttached) {
      throw const XrException(XrErrorCode.activityDetached);
    }
    if (!allowed) {
      throw const XrException(
        XrErrorCode.unsupported,
        'Request not available in the current state.',
      );
    }
  }
}
