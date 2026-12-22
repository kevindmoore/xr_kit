/// Android XR spatial UI for Flutter apps.
library;

import 'dart:async';

import 'src/hand.dart';
import 'src/model.dart';
import 'src/plane.dart';
import 'src/pose.dart';
import 'src/qr_code.dart';
import 'src/sound.dart';
import 'src/types.dart';
import 'xr_kit_platform_interface.dart';

export 'src/hand.dart' show XrHand, XrHandJoint, XrHandSide;
export 'src/model.dart'
    show XrModel, XrModelEvent, XrModelEventKind, XrModelInstance;
export 'src/qr_code.dart' show XrQrCode;
export 'src/plane.dart' show XrHit, XrPlane, XrPlaneLabel, XrPlaneType;
export 'src/sound.dart' show XrSound, XrSoundStream;
export 'src/pose.dart'
    show
        XrAnchor,
        XrPermission,
        XrPose,
        XrQuaternion,
        XrTrackedPose,
        XrTrackingState,
        XrVector3;

export 'src/types.dart'
    show
        XrCapabilities,
        XrDisplayBlendMode,
        XrErrorCode,
        XrException,
        XrExperimentalPanel,
        XrPanelParent,
        XrPanelPlacement,
        XrPanelRenderMode,
        XrSpaceMode,
        kXrDefaultPanelId,
        kXrMaxExperimentalPanels,
        kXrPanelMaxPx,
        kXrPanelMinPx;

/// Entry point for xr_kit.
///
/// Create one per screen or app, and call [dispose] when done. Creating and
/// disposing several controllers is safe; they share one native host.
///
/// ```dart
/// final xr = XrKit();
/// final caps = await xr.capabilities();
/// if (caps.canRequestFullSpace) await xr.requestFullSpace();
/// ```
class XrKit {
  XrKit({XrKitPlatform? platform})
    : _platform = platform ?? XrKitPlatform.instance;

  final XrKitPlatform _platform;
  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();
  StreamSubscription<XrCapabilities>? _subscription;
  final StreamController<XrModelEvent> _modelEvents =
      StreamController<XrModelEvent>.broadcast();
  StreamSubscription<XrModelEvent>? _modelSubscription;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// Current capabilities. Off Android this returns [XrCapabilities.unavailable].
  Future<XrCapabilities> capabilities() {
    _checkNotDisposed();
    return _platform.capabilities();
  }

  /// Asks the system for Full Space. Check [XrCapabilities.canRequestFullSpace]
  /// first, and observe [capabilityChanges] for the actual result.
  ///
  /// Throws [XrException] when the request cannot be made.
  Future<void> requestFullSpace() {
    _checkNotDisposed();
    return _platform.requestFullSpace();
  }

  /// Asks the system for Home Space. Throws [XrException] on failure.
  Future<void> requestHomeSpace() {
    _checkNotDisposed();
    return _platform.requestHomeSpace();
  }

  /// **Experimental.** Shows a second, independent Flutter UI in its own
  /// spatial panel beside the main one. Full Space only; switching to Home
  /// Space closes it.
  ///
  /// [entrypoint] names a top-level function marked
  /// `@pragma('vm:entry-point')` that calls `runApp`. It is looked up in
  /// your `main.dart` unless [libraryUri] names another library, such as
  /// `package:my_app/second_panel.dart` (needed in integration tests, where
  /// `main.dart` is not the root library). It runs in a second
  /// Flutter engine, so it has its own state and cannot share objects with
  /// the main UI.
  ///
  /// [id] names the panel. Opening an id that is already open replaces that
  /// panel; different ids open side by side, up to
  /// [kXrMaxExperimentalPanels] at once.
  ///
  /// [placement] picks the edge of the main panel it sits against, and
  /// [widthPx] x [heightPx] its size (each [kXrPanelMinPx]..[kXrPanelMaxPx]).
  /// A short, wide panel [XrPanelPlacement.below] works as a toolbar.
  /// With [pose] (relative to the main panel, as [experimentalPanelPose]
  /// reports it) the panel opens there instead. Without one, a panel whose
  /// [id] was open before in this run reopens where it was when it closed
  /// (wherever the user had moved it); pass [restoreLastPose] false to
  /// open it at [placement] anyway. Positions are kept in memory only;
  /// save [experimentalPanelPose] yourself to keep them across runs.
  ///
  /// [parent] picks what the panel is attached to. With
  /// [XrPanelParent.mainPanel] (the default) it follows when the user moves
  /// the main panel, and [pose] and [experimentalPanelPose] are relative to
  /// the main panel. With [XrPanelParent.activitySpace] it opens at
  /// [placement] but then stays put when the main panel moves, and poses
  /// are in activity space. A remembered position is converted when the
  /// same id reopens with the other parent. With [XrPanelParent.anchor]
  /// and [anchorId] the panel is attached to that anchor: it stays at that
  /// place in the room, its poses are in the anchor's space, and it closes
  /// when the anchor is detached. Together with [restoreAnchor] this puts
  /// panels back where they were after a restart.
  ///
  /// With [pinToSurfaces], a panel the user drags near a detected wall or
  /// table sticks to it and stays there as they walk around. This turns on
  /// plane detection, so it needs [XrPermission.sceneUnderstanding].
  ///
  /// Throws [ArgumentError] for a blank id or a size out of range, and
  /// [XrException] with [XrErrorCode.unsupported] outside Full Space, when
  /// too many panels are open, or when the panel can't be created.
  Future<XrExperimentalPanel> openExperimentalPanel({
    String id = kXrDefaultPanelId,
    required String entrypoint,
    String? libraryUri,
    XrPanelRenderMode renderMode = XrPanelRenderMode.surface,
    XrPanelPlacement placement = XrPanelPlacement.right,
    int widthPx = 720,
    int heightPx = 900,
    XrPose? pose,
    bool restoreLastPose = true,
    bool pinToSurfaces = false,
    XrPanelParent parent = XrPanelParent.mainPanel,
    String? anchorId,
  }) {
    _checkNotDisposed();
    if ((parent == XrPanelParent.anchor) != (anchorId != null)) {
      throw ArgumentError(
        'Pass anchorId exactly when parent is XrPanelParent.anchor.',
      );
    }
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'must not be blank');
    }
    RangeError.checkValueInInterval(
      widthPx,
      kXrPanelMinPx,
      kXrPanelMaxPx,
      'widthPx',
    );
    RangeError.checkValueInInterval(
      heightPx,
      kXrPanelMinPx,
      kXrPanelMaxPx,
      'heightPx',
    );
    return _platform.openExperimentalPanel(
      id: id,
      entrypoint: entrypoint,
      libraryUri: libraryUri,
      renderMode: renderMode,
      placement: placement,
      widthPx: widthPx,
      heightPx: heightPx,
      pose: pose,
      restoreLastPose: restoreLastPose,
      pinToSurfaces: pinToSurfaces,
      parent: parent,
      anchorId: anchorId,
    );
  }

  /// **Experimental.** Where the panel with [id] is now (the user can move
  /// panels by the system bar below them): relative to the main panel, or
  /// in activity space for a panel opened with
  /// [XrPanelParent.activitySpace].
  /// For a closed panel, where it was when it closed; null when no panel
  /// with [id] has been open in this run (or its position was forgotten).
  /// Pass it back to [openExperimentalPanel] to put the panel there.
  Future<XrPose?> experimentalPanelPose(String id) {
    _checkNotDisposed();
    return _platform.experimentalPanelPose(id);
  }

  /// **Experimental.** Forgets where the closed panel [id] was (every
  /// panel's, when [id] is null), so it next opens at its placement.
  Future<void> forgetExperimentalPanelPose({String? id}) {
    _checkNotDisposed();
    return _platform.forgetExperimentalPanelPose(id: id);
  }

  /// How the display shows app content: [XrDisplayBlendMode.additive] on
  /// see-through glasses (dark colours vanish), [XrDisplayBlendMode.alphaBlend]
  /// on opaque headsets, [XrDisplayBlendMode.noDisplay] on a phone.
  Future<XrDisplayBlendMode> displayBlendMode() {
    _checkNotDisposed();
    return _platform.displayBlendMode();
  }

  /// **Experimental.** Closes the panel opened with [id] and stops its
  /// engine, or closes every experimental panel when [id] is null. Does
  /// nothing when no panel matches.
  Future<void> closeExperimentalPanel({String? id}) {
    _checkNotDisposed();
    return _platform.closeExperimentalPanel(id: id);
  }

  /// True when [permission] is already granted.
  Future<bool> hasPermission(XrPermission permission) {
    _checkNotDisposed();
    return _platform.hasPermission(permission);
  }

  /// Asks the user for [permission] when it isn't granted yet, and
  /// completes with whether it is granted. The app must declare it in its
  /// `AndroidManifest.xml`; otherwise this throws [XrException] with
  /// [XrErrorCode.permissionDenied] naming the missing entry.
  Future<bool> requestPermission(XrPermission permission) {
    _checkNotDisposed();
    return _platform.requestPermission(permission);
  }

  /// The head (device) pose now, in perception space. The first call turns
  /// on device tracking. Poll it for updates.
  ///
  /// Needs [XrPermission.headTracking]; throws [XrException] with
  /// [XrErrorCode.permissionDenied] without it, and
  /// [XrErrorCode.unsupported] when the device can't track.
  Future<XrTrackedPose> headPose() {
    _checkNotDisposed();
    return _platform.headPose();
  }

  /// The [side] hand now, with every joint's pose while it is tracked.
  /// The first call turns on hand tracking. Poll it for updates; a hand
  /// out of view reports [XrTrackingState.paused] or `stopped` and no
  /// joints.
  ///
  /// Needs [XrPermission.handTracking].
  Future<XrHand> hand(XrHandSide side) {
    _checkNotDisposed();
    return _platform.hand(side);
  }

  /// Creates an anchor at [pose] (perception space). Anchors live until
  /// [detachAnchor] or the end of the XR session.
  ///
  /// With a [label], a small marker panel showing it is placed at the
  /// anchor, facing back along the pose's -z (toward someone who placed it
  /// looking forward). The marker needs Full Space to be seen and is
  /// removed with the anchor. Showing the first marker turns off
  /// SceneCore's panel depth testing for the whole scene, because with it
  /// on the marker flickers on the XREAL Aura, unless the app has chosen
  /// with [setPanelDepthTest].
  ///
  /// With [persist], the anchor is also saved on the device (Jetpack XR's
  /// `Anchor.persist`) and [XrAnchor.persistentId] is set; keep that id to
  /// [restoreAnchor] it after the app restarts. Saving can take a few
  /// seconds while the device maps the area.
  ///
  /// Needs [XrPermission.sceneUnderstanding] (persisting too). Throws
  /// [XrException] with [XrErrorCode.unsupported] when tracking is
  /// unavailable or the anchor can't be saved.
  Future<XrAnchor> createAnchor(
    XrPose pose, {
    String? label,
    bool persist = false,
  }) {
    _checkNotDisposed();
    return _platform.createAnchor(pose, label: label, persist: persist);
  }

  /// Brings back the anchor saved as [persistentId] (Jetpack XR's
  /// `Anchor.load`), waiting up to [timeout] for the device to recognise
  /// the room. Returns it tracking, at its saved place in today's
  /// perception space; or null when nothing is saved under that id, or the
  /// room isn't recognised in time (look around and try again).
  ///
  /// Needs [XrPermission.sceneUnderstanding].
  Future<XrAnchor?> restoreAnchor(
    String persistentId, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    _checkNotDisposed();
    return _platform.restoreAnchor(persistentId, timeout: timeout);
  }

  /// Deletes the saved anchor [persistentId] from the device. An anchor
  /// open now stays until detached.
  ///
  /// Throws [XrException] with [XrErrorCode.notFound] when nothing is
  /// saved under that id.
  Future<void> unpersistAnchor(String persistentId) {
    _checkNotDisposed();
    return _platform.unpersistAnchor(persistentId);
  }

  /// The ids of every anchor this app has saved on the device.
  Future<List<String>> persistedAnchorIds() {
    _checkNotDisposed();
    return _platform.persistedAnchorIds();
  }

  /// The main panel's pose: in perception space, or relative to anchor
  /// [anchorId] when set (save that to put the panel back after a restart).
  Future<XrPose> mainPanelPose({String? anchorId}) {
    _checkNotDisposed();
    return _platform.mainPanelPose(anchorId: anchorId);
  }

  /// Moves the main panel to [pose]: in perception space, or relative to
  /// anchor [anchorId] when set. A one-off move; the panel doesn't follow
  /// the anchor afterwards, and the user can still move it.
  ///
  /// Throws [XrException] with [XrErrorCode.notFound] for an unknown anchor.
  Future<void> setMainPanelPose(XrPose pose, {String? anchorId}) {
    _checkNotDisposed();
    return _platform.setMainPanelPose(pose, anchorId: anchorId);
  }

  /// Latest state of anchor [id], or null when it was detached or its
  /// session ended.
  Future<XrAnchor?> anchor(String id) {
    _checkNotDisposed();
    return _platform.anchor(id);
  }

  /// Detaches anchor [id], or every anchor when [id] is null.
  Future<void> detachAnchor({String? id}) {
    _checkNotDisposed();
    return _platform.detachAnchor(id: id);
  }

  /// Flat surfaces detected so far: floors, walls, tables, ceilings. The
  /// first call turns on plane detection and waits up to about 3 s for a
  /// first surface; look around the room to find more. Poll for updates.
  ///
  /// To put something on a surface, anchor it at [XrPlane.centerPose] (or
  /// above it) with [createAnchor].
  ///
  /// Needs [XrPermission.sceneUnderstanding]; throws [XrException] with
  /// [XrErrorCode.unsupported] when the device can't detect planes.
  Future<List<XrPlane>> planes() {
    _checkNotDisposed();
    return _platform.planes();
  }

  /// Casts a ray from [origin] along [direction] (perception space) and
  /// returns where it meets detected real surfaces, nearest first; empty
  /// when it hits nothing. To find what the user is looking at, pass the
  /// [headPose] position and its [XrPose.forward].
  ///
  /// The first call turns on plane detection, so early calls may find
  /// nothing until the device has seen the room (look around for a moment).
  /// Anchor content at [XrHit.pose] with [createAnchor].
  ///
  /// Needs [XrPermission.sceneUnderstanding]. Throws [ArgumentError] for a
  /// zero [direction].
  Future<List<XrHit>> hitTest(XrVector3 origin, XrVector3 direction) {
    _checkNotDisposed();
    if (direction.length == 0) {
      throw ArgumentError.value(direction, 'direction', 'must not be zero');
    }
    return _platform.hitTest(origin, direction);
  }

  /// Loads a short sound (a few seconds of WAV, OGG or MP3) from a Flutter
  /// [asset] key or a file [path]. Pass exactly one. Completes once the
  /// sound can play.
  ///
  /// Throws [XrException] with [XrErrorCode.notFound] when the asset or
  /// file doesn't exist, and [XrErrorCode.unsupported] when it can't be
  /// decoded.
  Future<XrSound> loadSound({String? asset, String? path}) {
    _checkNotDisposed();
    if ((asset == null) == (path == null)) {
      throw ArgumentError('Pass exactly one of asset or path.');
    }
    return _platform.loadSound(asset: asset, path: path);
  }

  /// Plays [sound] as a point in space: at anchor [anchorId], or at the
  /// main panel when null. Turn your head or walk around and it stays
  /// there. [volume] is 0 to 1; with [loop] it repeats until [stopSound].
  ///
  /// When the system has no spatial audio it plays as plain stereo and the
  /// returned stream's [XrSoundStream.spatial] is false. Detaching the
  /// anchor stops the sounds playing at it. Throws [XrException] with
  /// [XrErrorCode.notFound] for an unknown sound or anchor.
  Future<XrSoundStream> playSound(
    XrSound sound, {
    String? anchorId,
    double volume = 1.0,
    bool loop = false,
  }) {
    _checkNotDisposed();
    if (volume.isNaN || volume < 0 || volume > 1) {
      throw RangeError.range(volume, 0, 1, 'volume');
    }
    return _platform.playSound(
      sound,
      anchorId: anchorId,
      volume: volume,
      loop: loop,
    );
  }

  /// Stops [stream]. No-op when it has already finished.
  Future<void> stopSound(XrSoundStream stream) {
    _checkNotDisposed();
    return _platform.stopSound(stream);
  }

  /// Unloads [sound], or every loaded sound when null.
  Future<void> unloadSound([XrSound? sound]) {
    _checkNotDisposed();
    return _platform.unloadSound(sound);
  }

  /// Loads a glTF 2.0 model (`.glb`, or a self-contained `.gltf`) from a
  /// Flutter [asset] key or a file [path]. Pass exactly one. Load once and
  /// place it as many times as you like.
  ///
  /// Throws [XrException] with [XrErrorCode.notFound] when the asset or
  /// file doesn't exist, and [XrErrorCode.unsupported] when it can't be
  /// parsed.
  Future<XrModel> loadModel({String? asset, String? path}) {
    _checkNotDisposed();
    if ((asset == null) == (path == null)) {
      throw ArgumentError('Pass exactly one of asset or path.');
    }
    return _platform.loadModel(asset: asset, path: path);
  }

  /// Places a copy of [model] at [pose], scaled by [scale] (1 = the
  /// model's own size, in meters).
  ///
  /// With [anchorId], [pose] is relative to that anchor (so `XrPose()`
  /// puts it right at the anchor) and the model follows it; detaching the
  /// anchor removes the model. Without one, [pose] is in perception space,
  /// like [headPose], and is fixed in the room at the time of placing;
  /// prefer an anchor for anything that should stay put.
  ///
  /// Needs Full Space: throws [XrException] with [XrErrorCode.unsupported]
  /// in Home Space, and [XrErrorCode.notFound] for an unknown model or
  /// anchor.
  Future<XrModelInstance> placeModel(
    XrModel model,
    XrPose pose, {
    String? anchorId,
    double scale = 1.0,
  }) {
    _checkNotDisposed();
    _checkScale(scale);
    return _platform.placeModel(model, pose, anchorId: anchorId, scale: scale);
  }

  /// Moves [instance] to [pose], in the same space it was placed in
  /// (relative to its anchor, or perception space), and sets its [scale].
  Future<void> moveModel(
    XrModelInstance instance,
    XrPose pose, {
    double scale = 1.0,
  }) {
    _checkNotDisposed();
    _checkScale(scale);
    return _platform.moveModel(instance, pose, scale: scale);
  }

  /// Lets the user grab and move [instance] with the system's move gesture
  /// ([movable]) and tap it ([tappable]). Both off makes it inert again.
  /// What they do arrives on [modelEvents].
  ///
  /// Throws [XrException] with [XrErrorCode.notFound] for a removed model,
  /// and [XrErrorCode.unsupported] when the system refuses.
  Future<void> setModelInteraction(
    XrModelInstance instance, {
    bool movable = true,
    bool tappable = true,
  }) {
    _checkNotDisposed();
    return _platform.setModelInteraction(
      instance,
      movable: movable,
      tappable: tappable,
    );
  }

  /// Taps and moves of models made interactive with [setModelInteraction].
  Stream<XrModelEvent> get modelEvents {
    _checkNotDisposed();
    _modelSubscription ??= _platform.modelEvents.listen(_modelEvents.add);
    return _modelEvents.stream;
  }

  /// QR codes the device can see now. The first call turns on QR
  /// detection and waits up to about 2 s for a code; poll for updates.
  /// Anchor content at [XrQrCode.centerPose] with [createAnchor].
  ///
  /// Needs [XrPermission.sceneUnderstanding]; throws [XrException] with
  /// [XrErrorCode.unsupported] when the device can't read QR codes.
  Future<List<XrQrCode>> qrCodes() {
    _checkNotDisposed();
    return _platform.qrCodes();
  }

  /// Removes [instance], or every placed model when null. The models stay
  /// loaded.
  Future<void> removeModel([XrModelInstance? instance]) {
    _checkNotDisposed();
    return _platform.removeModel(instance);
  }

  /// Unloads [model] and removes its placed copies, or unloads every
  /// model when null.
  Future<void> unloadModel([XrModel? model]) {
    _checkNotDisposed();
    return _platform.unloadModel(model);
  }

  /// Surrounds the user with [model] as the app's environment, or restores
  /// the system default when null. The model is drawn around the user's
  /// starting position, so make it large and facing inward (a room, a
  /// dome). It stays loaded while in use; unloading it restores the
  /// default.
  ///
  /// Needs Full Space: throws [XrException] with [XrErrorCode.unsupported]
  /// otherwise, and [XrErrorCode.notFound] for an unloaded model. On
  /// optical see-through glasses the room stays visible through it.
  Future<void> setEnvironment(XrModel? model) {
    _checkNotDisposed();
    return _platform.setEnvironment(model);
  }

  /// Asks for passthrough (the camera view of the room) at [opacity], 0
  /// for none to 1 for full, or drops the app's preference when null. The
  /// system decides; read [passthroughOpacity] for what it chose.
  ///
  /// Needs Full Space; throws [XrException] with
  /// [XrErrorCode.unsupported] otherwise.
  Future<void> setPassthroughOpacity(double? opacity) {
    _checkNotDisposed();
    if (opacity != null && (opacity.isNaN || opacity < 0 || opacity > 1)) {
      throw RangeError.range(opacity, 0, 1, 'opacity');
    }
    return _platform.setPassthroughOpacity(opacity);
  }

  /// The passthrough opacity the system is using now, 0 to 1.
  Future<double> passthroughOpacity() {
    _checkNotDisposed();
    return _platform.passthroughOpacity();
  }

  /// Whether panels hide whatever is behind them in depth, and are hidden
  /// by 3D content in front of them. SceneCore turns this on by default.
  ///
  /// xr_kit turns it off when it shows the first anchor marker, because
  /// markers flicker with it on (seen on the XREAL Aura). Once you call
  /// this, your choice is kept for the rest of the app's life and markers
  /// leave it alone. Turn it on when 3D models should pass in front of and
  /// behind panels correctly.
  Future<void> setPanelDepthTest(bool enabled) {
    _checkNotDisposed();
    return _platform.setPanelDepthTest(enabled);
  }

  void _checkScale(double scale) {
    if (!scale.isFinite || scale <= 0) {
      throw ArgumentError.value(scale, 'scale', 'must be greater than 0');
    }
  }

  /// Capability changes pushed by the host (Activity attach/detach, mode
  /// changes). Closes when this controller is disposed.
  Stream<XrCapabilities> get capabilityChanges {
    _checkNotDisposed();
    _subscription ??= _platform.capabilityChanges.listen(
      _changes.add,
      onError: _changes.addError,
    );
    return _changes.stream;
  }

  /// Releases this controller's listeners. Safe to call more than once.
  ///
  /// Completes without waiting for listeners or the upstream cancel. Awaiting
  /// those would block a paused listener, and under Flutter 3.50's
  /// `testWidgets` an awaited `StreamSubscription.cancel()` hangs teardown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    unawaited(_changes.close());
    unawaited(_modelSubscription?.cancel());
    _modelSubscription = null;
    unawaited(_modelEvents.close());
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('XrKit used after dispose().');
  }
}
