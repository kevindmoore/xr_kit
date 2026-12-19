import 'package:pigeon/pigeon.dart';

// Internal bridge between the Dart API and the Kotlin host. Generated
// bindings are private to the package; consumers use lib/xr_kit.dart.
//
// After editing this file, regenerate Dart and Kotlin together:
//   dart run pigeon --input pigeons/messages.dart
//
// Schema version: bump [kXrKitSchemaVersion] in lib/src/xr_kit.dart and
// XrKitPlugin.SCHEMA_VERSION together whenever a message changes shape.

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'xr_kit',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut:
        'android/src/main/kotlin/com/mastertechsoftware/xr_kit/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.mastertechsoftware.xr_kit'),
  ),
)
/// Space mode as reported by the host.
enum SpaceModeMessage {
  /// Device has no Android XR spatial support.
  unavailable,

  /// Device supports spatial UI but no XR session is active (Activity
  /// detached, or session creation failed).
  unknown,
  home,
  full,
}

/// Immutable snapshot of what the device and current Activity can do.
class CapabilitiesMessage {
  CapabilitiesMessage({
    required this.schemaVersion,
    required this.spatialApiSupported,
    required this.spatialApiVersion,
    required this.openXrSupported,
    required this.openXrVersion,
    required this.activityAttached,
    required this.spaceMode,
    required this.canRequestFullSpace,
    required this.canRequestHomeSpace,
    required this.sdkInt,
    required this.deviceModel,
    this.sessionMessage,
  });

  int schemaVersion;

  /// `android.software.xr.api.spatial` is present.
  bool spatialApiSupported;

  /// Feature version for the spatial API, or 0 when absent.
  int spatialApiVersion;

  /// `android.software.xr.api.openxr` is present.
  bool openXrSupported;

  /// Feature version for OpenXR, or 0 when absent.
  int openXrVersion;

  bool activityAttached;
  SpaceModeMessage spaceMode;
  bool canRequestFullSpace;
  bool canRequestHomeSpace;
  int sdkInt;
  String deviceModel;

  /// Why the XR session is unavailable on a spatial device, for diagnostics.
  String? sessionMessage;
}

/// How the secondary panel's FlutterView renders.
enum PanelRenderModeMessage { surface, texture }

/// Which edge of the main panel the secondary panel sits against.
enum PanelPlacementMessage { right, left, above, below }

/// Runtime permissions xr_kit can request.
enum XrPermissionMessage {
  /// `android.permission.HEAD_TRACKING`: head pose.
  headTracking,

  /// `android.permission.SCENE_UNDERSTANDING_COARSE`: anchors.
  sceneUnderstanding,

  /// `android.permission.HAND_TRACKING`: hand joints.
  handTracking,
}

enum HandSideMessage { left, right }

/// One hand. [joints] holds 7 numbers per joint (px, py, pz, qx, qy, qz,
/// qw) in Jetpack XR's `HandJointType` order (palm, wrist, then thumb to
/// little finger, metacarpal to tip): 26 joints, 182 numbers. Empty when
/// the hand isn't tracked.
class HandMessage {
  HandMessage({
    required this.side,
    required this.trackingState,
    required this.joints,
  });

  HandSideMessage side;
  TrackingStateMessage trackingState;
  List<double> joints;
}

enum TrackingStateMessage { tracking, paused, stopped }

/// Position in meters and orientation as a unit quaternion, in the
/// session's perception (world) space: +x right, +y up, -z forward.
class PoseMessage {
  PoseMessage({
    required this.px,
    required this.py,
    required this.pz,
    required this.qx,
    required this.qy,
    required this.qz,
    required this.qw,
  });

  double px;
  double py;
  double pz;
  double qx;
  double qy;
  double qz;
  double qw;
}

class TrackedPoseMessage {
  TrackedPoseMessage({required this.pose, required this.trackingState});

  PoseMessage pose;
  TrackingStateMessage trackingState;
}

class AnchorMessage {
  AnchorMessage({
    required this.id,
    required this.pose,
    required this.trackingState,
  });

  String id;
  PoseMessage pose;
  TrackingStateMessage trackingState;
}

enum PlaneTypeMessage { horizontalUp, horizontalDown, vertical }

enum PlaneLabelMessage { unknown, wall, floor, ceiling, table }

/// A detected flat surface. [centerPose] is in perception space, with +y
/// along the surface normal. [width] and [depth] are the extents along the
/// center pose's x and z. [polygon] is the outline as x, z pairs in the
/// center pose's frame.
class PlaneMessage {
  PlaneMessage({
    required this.id,
    required this.type,
    required this.label,
    required this.centerPose,
    required this.width,
    required this.depth,
    required this.polygon,
    required this.trackingState,
  });

  String id;
  PlaneTypeMessage type;
  PlaneLabelMessage label;
  PoseMessage centerPose;
  double width;
  double depth;
  List<double> polygon;
  TrackingStateMessage trackingState;
}

/// A sound that started playing.
class SoundStreamMessage {
  SoundStreamMessage({required this.streamId, required this.spatial});

  int streamId;

  /// False when the system can't spatialize it and it plays as plain
  /// stereo instead.
  bool spatial;
}

/// A placed copy of a 3D model. Size is the model's bounding box in its
/// own units (meters for glTF), before the instance's scale.
class ModelInstanceMessage {
  ModelInstanceMessage({
    required this.id,
    required this.width,
    required this.height,
    required this.depth,
  });

  String id;
  double width;
  double height;
  double depth;
}

/// Result of opening the experimental secondary panel.
class SecondaryPanelMessage {
  SecondaryPanelMessage({
    required this.id,
    required this.startupMs,
    required this.widthPx,
    required this.heightPx,
    required this.renderMode,
    required this.placement,
  });

  /// The caller-chosen id the panel was opened with.
  String id;

  /// From the request until the panel's first Flutter frame.
  int startupMs;
  int widthPx;
  int heightPx;
  PanelRenderModeMessage renderMode;
  PanelPlacementMessage placement;
}

@HostApi()
abstract class XrKitHostApi {
  CapabilitiesMessage getCapabilities();

  /// Fails with a typed error code when the request cannot be made.
  @async
  void requestFullSpace();

  @async
  void requestHomeSpace();

  /// Experimental (plan row 06): runs [entrypoint] in a second Flutter
  /// engine and shows it in its own panel against one edge of the main
  /// panel ([placement]), sized [widthPx] x [heightPx]. Full Space only.
  /// Completes after the panel's first frame. Opening with an [id] that is
  /// already open replaces that panel; different ids open side by side.
  @async
  SecondaryPanelMessage openSecondaryPanel(
    String id,
    String entrypoint,
    String? libraryUri,
    PanelRenderModeMessage renderMode,
    PanelPlacementMessage placement,
    int widthPx,
    int heightPx,
  );

  /// Closes the panel with [id] and destroys its engine, or every panel
  /// when [id] is null. No-op when nothing matches.
  void closeSecondaryPanel(String? id);

  /// True when [permission] is already granted.
  bool hasPermission(XrPermissionMessage permission);

  /// Shows the system prompt when needed. Completes with the result.
  @async
  bool requestPermission(XrPermissionMessage permission);

  /// The head (device) pose now. Turns on device tracking the first time.
  @async
  TrackedPoseMessage getHeadPose();

  /// The [side] hand now. Turns on hand tracking the first time.
  @async
  HandMessage getHand(HandSideMessage side);

  /// Creates an anchor at [pose] (perception space). With a [label], also
  /// shows a small marker panel with that text at the anchor.
  @async
  AnchorMessage createAnchor(PoseMessage pose, String? label);

  /// Surfaces detected so far, without those merged into others. The first
  /// call turns on plane detection, so it may return few or none at first.
  @async
  List<PlaneMessage> getPlanes();

  /// Latest pose of anchor [id], or null when there is no such anchor.
  AnchorMessage? getAnchor(String id);

  /// Detaches anchor [id], or every anchor when [id] is null.
  void detachAnchor(String? id);

  /// Loads a short sound from a Flutter [asset] key or a file [path]
  /// (exactly one is set). Completes with its id once it can play.
  @async
  int loadSound(String? asset, String? path);

  /// Plays sound [soundId] from anchor [anchorId], or from the main panel
  /// when null. [volume] is 0 to 1.
  @async
  SoundStreamMessage playSound(
    int soundId,
    String? anchorId,
    double volume,
    bool loop,
  );

  /// Stops one playing stream. No-op when it has already ended.
  void stopSound(int streamId);

  /// Unloads sound [soundId], or every sound when null.
  void unloadSound(int? soundId);

  /// Loads a glTF 2.0 model (.glb or .gltf) from a Flutter [asset] key or a
  /// file [path] (exactly one is set). Completes with its id.
  @async
  int loadModel(String? asset, String? path);

  /// Places a copy of model [modelId] at [pose], scaled by [scale]. The
  /// pose is relative to anchor [anchorId] when set (the model then moves
  /// with the anchor), otherwise it's in perception space.
  @async
  ModelInstanceMessage placeModel(
    int modelId,
    PoseMessage pose,
    String? anchorId,
    double scale,
  );

  /// Moves placed model [instanceId] to [pose] (same space it was placed
  /// in) and sets its [scale].
  void moveModel(String instanceId, PoseMessage pose, double scale);

  /// Removes placed model [instanceId], or every placed model when null.
  void removeModel(String? instanceId);

  /// Unloads model [modelId] and removes its placed copies, or unloads
  /// every model when null.
  void unloadModel(int? modelId);

  /// Surrounds the user with loaded model [modelId] as the app's
  /// environment (Full Space), or restores the system default when null.
  void setEnvironment(int? modelId);

  /// Asks for passthrough at [opacity] (0 = none, 1 = full), or drops the
  /// app's preference when null. The system may not honor it.
  void setPassthroughOpacity(double? opacity);

  /// Passthrough opacity the system is using now (0 to 1).
  double getPassthroughOpacity();

  /// Whether panels hide whatever is behind them in depth (the default).
  /// xr_kit turns this off the first time it shows an anchor marker,
  /// because markers flicker with it on, unless the app has set it here.
  void setPanelDepthTest(bool enabled);
}

@FlutterApi()
abstract class XrKitFlutterApi {
  /// Sent when the Activity attaches/detaches or the space mode changes.
  void onCapabilitiesChanged(CapabilitiesMessage capabilities);
}
