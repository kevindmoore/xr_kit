import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'src/messages.g.dart';
import 'src/hand.dart';
import 'src/model.dart';
import 'src/plane.dart';
import 'src/pose.dart';
import 'src/qr_code.dart';
import 'src/sound.dart';
import 'src/types.dart';
import 'xr_kit_platform_interface.dart';

/// [XrKitPlatform] backed by the Android host through Pigeon.
///
/// The host pushes changes through a single global channel, so this class
/// registers one handler for the lifetime of the process and fans changes
/// out through a broadcast stream.
class PigeonXrKit extends XrKitPlatform {
  PigeonXrKit({@visibleForTesting XrKitHostApi? api})
    : _hostApi = api ?? XrKitHostApi();

  final XrKitHostApi _hostApi;
  final StreamController<XrCapabilities> _changes =
      StreamController<XrCapabilities>.broadcast();
  bool _listening = false;
  final StreamController<XrModelEvent> _modelEvents =
      StreamController<XrModelEvent>.broadcast();

  @override
  Future<XrCapabilities> capabilities() async {
    _ensureListening();
    try {
      return fromMessage(await _hostApi.getCapabilities());
    } on PlatformException catch (e) {
      // No Android host (non-Android platform or plugin not registered).
      if (e.code == 'channel-error') return XrCapabilities.unavailable;
      throw toXrException(e);
    }
  }

  @override
  Future<void> requestFullSpace() => _guard(_hostApi.requestFullSpace);

  @override
  Future<void> requestHomeSpace() => _guard(_hostApi.requestHomeSpace);

  @override
  Stream<XrCapabilities> get capabilityChanges {
    _ensureListening();
    return _changes.stream;
  }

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
  }) => _guard(() async {
    final m = await _hostApi.openSecondaryPanel(
      id,
      entrypoint,
      libraryUri,
      switch (renderMode) {
        XrPanelRenderMode.surface => PanelRenderModeMessage.surface,
        XrPanelRenderMode.texture => PanelRenderModeMessage.texture,
      },
      switch (placement) {
        XrPanelPlacement.right => PanelPlacementMessage.right,
        XrPanelPlacement.left => PanelPlacementMessage.left,
        XrPanelPlacement.above => PanelPlacementMessage.above,
        XrPanelPlacement.below => PanelPlacementMessage.below,
      },
      widthPx,
      heightPx,
      pose == null ? null : poseToMessage(pose),
      restoreLastPose,
      pinToSurfaces,
      switch (parent) {
        XrPanelParent.mainPanel => PanelParentMessage.mainPanel,
        XrPanelParent.activitySpace => PanelParentMessage.activitySpace,
        XrPanelParent.anchor => PanelParentMessage.anchor,
      },
      anchorId,
    );
    return XrExperimentalPanel(
      id: m.id,
      startup: Duration(milliseconds: m.startupMs),
      widthPx: m.widthPx,
      heightPx: m.heightPx,
      renderMode: switch (m.renderMode) {
        PanelRenderModeMessage.surface => XrPanelRenderMode.surface,
        PanelRenderModeMessage.texture => XrPanelRenderMode.texture,
      },
      placement: switch (m.placement) {
        PanelPlacementMessage.right => XrPanelPlacement.right,
        PanelPlacementMessage.left => XrPanelPlacement.left,
        PanelPlacementMessage.above => XrPanelPlacement.above,
        PanelPlacementMessage.below => XrPanelPlacement.below,
      },
      parent: parent,
      anchorId: anchorId,
    );
  });

  @override
  Future<XrPose?> experimentalPanelPose(String id) => _guard(() async {
    final m = await _hostApi.getSecondaryPanelPose(id);
    return m == null ? null : poseFromMessage(m);
  });

  @override
  Future<void> forgetExperimentalPanelPose({String? id}) =>
      _guard(() => _hostApi.forgetSecondaryPanelPose(id));

  @override
  Future<XrDisplayBlendMode> displayBlendMode() => _guard(
    () async => switch (await _hostApi.getDisplayBlendMode()) {
      DisplayBlendModeMessage.additive => XrDisplayBlendMode.additive,
      DisplayBlendModeMessage.alphaBlend => XrDisplayBlendMode.alphaBlend,
      DisplayBlendModeMessage.noDisplay => XrDisplayBlendMode.noDisplay,
      DisplayBlendModeMessage.unknown => XrDisplayBlendMode.unknown,
    },
  );

  @override
  Future<void> closeExperimentalPanel({String? id}) =>
      _guard(() => _hostApi.closeSecondaryPanel(id));

  @override
  Future<bool> hasPermission(XrPermission permission) =>
      _guard(() => _hostApi.hasPermission(_permission(permission)));

  @override
  Future<bool> requestPermission(XrPermission permission) =>
      _guard(() => _hostApi.requestPermission(_permission(permission)));

  @override
  Future<XrTrackedPose> headPose() => _guard(() async {
    final m = await _hostApi.getHeadPose();
    return XrTrackedPose(poseFromMessage(m.pose), _tracking(m.trackingState));
  });

  @override
  Future<XrHand> hand(XrHandSide side) => _guard(() async {
    final m = await _hostApi.getHand(switch (side) {
      XrHandSide.left => HandSideMessage.left,
      XrHandSide.right => HandSideMessage.right,
    });
    return handFromMessage(m);
  });

  /// Unpacks [HandMessage.joints] (7 numbers per joint, [XrHandJoint]
  /// order). A list of the wrong length is treated as untracked.
  @visibleForTesting
  static XrHand handFromMessage(HandMessage m) {
    final side = switch (m.side) {
      HandSideMessage.left => XrHandSide.left,
      HandSideMessage.right => XrHandSide.right,
    };
    final v = m.joints;
    final joints = <XrHandJoint, XrPose>{};
    if (v.length == XrHandJoint.values.length * 7) {
      for (final j in XrHandJoint.values) {
        final o = j.index * 7;
        joints[j] = XrPose(
          XrVector3(v[o], v[o + 1], v[o + 2]),
          XrQuaternion(v[o + 3], v[o + 4], v[o + 5], v[o + 6]),
        );
      }
    }
    return XrHand(
      side: side,
      trackingState: _tracking(m.trackingState),
      joints: joints,
    );
  }

  @override
  Future<XrAnchor> createAnchor(
    XrPose pose, {
    String? label,
    bool persist = false,
  }) => _guard(
    () async => _anchor(
      await _hostApi.createAnchor(poseToMessage(pose), label, persist),
    ),
  );

  @override
  Future<XrAnchor?> restoreAnchor(
    String persistentId, {
    required Duration timeout,
  }) => _guard(() async {
    final m = await _hostApi.restoreAnchor(
      persistentId,
      timeout.inMilliseconds,
    );
    return m == null ? null : _anchor(m);
  });

  @override
  Future<void> unpersistAnchor(String persistentId) =>
      _guard(() => _hostApi.unpersistAnchor(persistentId));

  @override
  Future<List<String>> persistedAnchorIds() =>
      _guard(_hostApi.getPersistedAnchorIds);

  @override
  Future<XrPose> mainPanelPose({String? anchorId}) => _guard(
    () async => poseFromMessage(await _hostApi.getMainPanelPose(anchorId)),
  );

  @override
  Future<void> setMainPanelPose(XrPose pose, {String? anchorId}) =>
      _guard(() => _hostApi.setMainPanelPose(poseToMessage(pose), anchorId));

  @override
  Future<XrAnchor?> anchor(String id) => _guard(() async {
    final m = await _hostApi.getAnchor(id);
    return m == null ? null : _anchor(m);
  });

  @override
  Future<void> detachAnchor({String? id}) =>
      _guard(() => _hostApi.detachAnchor(id));

  @override
  Future<XrSound> loadSound({String? asset, String? path}) => _guard(
    () async => XrSound(await _hostApi.loadSound(asset, path), asset ?? path!),
  );

  @override
  Future<XrSoundStream> playSound(
    XrSound sound, {
    String? anchorId,
    required double volume,
    required bool loop,
  }) => _guard(() async {
    final m = await _hostApi.playSound(sound.id, anchorId, volume, loop);
    return XrSoundStream(
      id: m.streamId,
      spatial: m.spatial,
      anchorId: anchorId,
    );
  });

  @override
  Future<void> stopSound(XrSoundStream stream) =>
      _guard(() => _hostApi.stopSound(stream.id));

  @override
  Future<void> unloadSound([XrSound? sound]) =>
      _guard(() => _hostApi.unloadSound(sound?.id));

  @override
  Future<List<XrPlane>> planes() => _guard(
    () async => [
      for (final m in await _hostApi.getPlanes()) planeFromMessage(m),
    ],
  );

  @override
  Future<List<XrHit>> hitTest(XrVector3 origin, XrVector3 direction) =>
      _guard(() async {
        final hits = await _hostApi.hitTest(
          origin.x,
          origin.y,
          origin.z,
          direction.x,
          direction.y,
          direction.z,
        );
        return [
          for (final h in hits)
            XrHit(
              pose: poseFromMessage(h.pose),
              distance: h.distance,
              planeId: h.planeId,
            ),
        ];
      });

  /// Unpacks [PlaneMessage.polygon] (x, z pairs). An odd trailing number
  /// is ignored.
  @visibleForTesting
  static XrPlane planeFromMessage(PlaneMessage m) {
    final v = m.polygon;
    return XrPlane(
      id: m.id,
      type: switch (m.type) {
        PlaneTypeMessage.horizontalUp => XrPlaneType.horizontalUp,
        PlaneTypeMessage.horizontalDown => XrPlaneType.horizontalDown,
        PlaneTypeMessage.vertical => XrPlaneType.vertical,
      },
      label: switch (m.label) {
        PlaneLabelMessage.unknown => XrPlaneLabel.unknown,
        PlaneLabelMessage.wall => XrPlaneLabel.wall,
        PlaneLabelMessage.floor => XrPlaneLabel.floor,
        PlaneLabelMessage.ceiling => XrPlaneLabel.ceiling,
        PlaneLabelMessage.table => XrPlaneLabel.table,
      },
      centerPose: poseFromMessage(m.centerPose),
      width: m.width,
      depth: m.depth,
      polygon: [
        for (var i = 0; i + 1 < v.length; i += 2) XrVector3(v[i], 0, v[i + 1]),
      ],
      trackingState: _tracking(m.trackingState),
    );
  }

  @override
  Future<XrModel> loadModel({String? asset, String? path}) => _guard(
    () async => XrModel(await _hostApi.loadModel(asset, path), asset ?? path!),
  );

  @override
  Future<XrModelInstance> placeModel(
    XrModel model,
    XrPose pose, {
    String? anchorId,
    required double scale,
  }) => _guard(() async {
    final m = await _hostApi.placeModel(
      model.id,
      poseToMessage(pose),
      anchorId,
      scale,
    );
    return XrModelInstance(
      id: m.id,
      model: model,
      size: XrVector3(m.width, m.height, m.depth),
      anchorId: anchorId,
    );
  });

  @override
  Future<void> moveModel(
    XrModelInstance instance,
    XrPose pose, {
    required double scale,
  }) =>
      _guard(() => _hostApi.moveModel(instance.id, poseToMessage(pose), scale));

  @override
  Future<void> setModelInteraction(
    XrModelInstance instance, {
    required bool movable,
    required bool tappable,
  }) => _guard(
    () => _hostApi.setModelInteraction(instance.id, movable, tappable),
  );

  @override
  Stream<XrModelEvent> get modelEvents {
    _ensureListening();
    return _modelEvents.stream;
  }

  @visibleForTesting
  static XrModelEvent modelEventFromMessage(ModelEventMessage m) =>
      XrModelEvent(
        instanceId: m.instanceId,
        kind: switch (m.kind) {
          ModelEventKindMessage.tap => XrModelEventKind.tap,
          ModelEventKindMessage.moveStart => XrModelEventKind.moveStart,
          ModelEventKindMessage.moveEnd => XrModelEventKind.moveEnd,
        },
        pose: poseFromMessage(m.pose),
      );

  @override
  Future<List<XrQrCode>> qrCodes() => _guard(
    () async => [
      for (final m in await _hostApi.getQrCodes())
        XrQrCode(
          id: m.id,
          data: m.data,
          centerPose: poseFromMessage(m.centerPose),
          width: m.width,
          height: m.height,
          trackingState: _tracking(m.trackingState),
        ),
    ],
  );

  @override
  Future<void> removeModel([XrModelInstance? instance]) =>
      _guard(() => _hostApi.removeModel(instance?.id));

  @override
  Future<void> unloadModel([XrModel? model]) =>
      _guard(() => _hostApi.unloadModel(model?.id));

  @override
  Future<void> setEnvironment(XrModel? model) =>
      _guard(() => _hostApi.setEnvironment(model?.id));

  @override
  Future<void> setPassthroughOpacity(double? opacity) =>
      _guard(() => _hostApi.setPassthroughOpacity(opacity));

  @override
  Future<double> passthroughOpacity() => _guard(_hostApi.getPassthroughOpacity);

  @override
  Future<void> setPanelDepthTest(bool enabled) =>
      _guard(() => _hostApi.setPanelDepthTest(enabled));

  static XrPermissionMessage _permission(XrPermission p) => switch (p) {
    XrPermission.headTracking => XrPermissionMessage.headTracking,
    XrPermission.sceneUnderstanding => XrPermissionMessage.sceneUnderstanding,
    XrPermission.handTracking => XrPermissionMessage.handTracking,
  };

  static XrTrackingState _tracking(TrackingStateMessage m) => switch (m) {
    TrackingStateMessage.tracking => XrTrackingState.tracking,
    TrackingStateMessage.paused => XrTrackingState.paused,
    TrackingStateMessage.stopped => XrTrackingState.stopped,
  };

  static XrAnchor _anchor(AnchorMessage m) => XrAnchor(
    id: m.id,
    pose: poseFromMessage(m.pose),
    trackingState: _tracking(m.trackingState),
    persistentId: m.persistentId,
  );

  @visibleForTesting
  static XrPose poseFromMessage(PoseMessage m) =>
      XrPose(XrVector3(m.px, m.py, m.pz), XrQuaternion(m.qx, m.qy, m.qz, m.qw));

  @visibleForTesting
  static PoseMessage poseToMessage(XrPose p) => PoseMessage(
    px: p.position.x,
    py: p.position.y,
    pz: p.position.z,
    qx: p.orientation.x,
    qy: p.orientation.y,
    qz: p.orientation.z,
    qw: p.orientation.w,
  );

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw toXrException(e);
    }
  }

  void _ensureListening() {
    if (_listening) return;
    _listening = true;
    XrKitFlutterApi.setUp(_FlutterApiHandler(this));
  }

  void _onCapabilitiesChanged(CapabilitiesMessage message) {
    final XrCapabilities caps;
    try {
      caps = fromMessage(message);
    } on XrException catch (e) {
      _changes.addError(e);
      return;
    }
    _changes.add(caps);
  }

  /// Converts a host message, checking the bridge schema version.
  @visibleForTesting
  static XrCapabilities fromMessage(CapabilitiesMessage m) {
    if (m.schemaVersion != kXrKitSchemaVersion) {
      throw XrException(
        XrErrorCode.schemaMismatch,
        'Host schema ${m.schemaVersion}, Dart schema $kXrKitSchemaVersion. '
        'Rebuild the app after updating xr_kit.',
      );
    }
    return XrCapabilities(
      spatialApiSupported: m.spatialApiSupported,
      spatialApiVersion: m.spatialApiVersion,
      openXrSupported: m.openXrSupported,
      openXrVersion: m.openXrVersion,
      activityAttached: m.activityAttached,
      spaceMode: switch (m.spaceMode) {
        SpaceModeMessage.unavailable => XrSpaceMode.unavailable,
        SpaceModeMessage.unknown => XrSpaceMode.unknown,
        SpaceModeMessage.home => XrSpaceMode.home,
        SpaceModeMessage.full => XrSpaceMode.full,
      },
      canRequestFullSpace: m.canRequestFullSpace,
      canRequestHomeSpace: m.canRequestHomeSpace,
      sdkInt: m.sdkInt,
      deviceModel: m.deviceModel,
      sessionMessage: m.sessionMessage,
    );
  }

  /// Maps a host error code to a typed [XrException].
  @visibleForTesting
  static XrException toXrException(PlatformException e) {
    if (e.code == 'channel-error') {
      return XrException(
        XrErrorCode.unsupported,
        'xr_kit host is not available on this platform.',
      );
    }
    final code = XrErrorCode.values.firstWhere(
      (c) => c.name == e.code,
      orElse: () => XrErrorCode.unknown,
    );
    return XrException(code, e.message ?? e.code);
  }
}

class _FlutterApiHandler implements XrKitFlutterApi {
  _FlutterApiHandler(this._owner);

  final PigeonXrKit _owner;

  @override
  void onCapabilitiesChanged(CapabilitiesMessage capabilities) =>
      _owner._onCapabilitiesChanged(capabilities);

  @override
  void onModelEvent(ModelEventMessage event) =>
      _owner._modelEvents.add(PigeonXrKit.modelEventFromMessage(event));
}
