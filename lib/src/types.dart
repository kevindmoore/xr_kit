import 'package:flutter/foundation.dart';

/// Bridge schema version. Must match `XrKitPlugin.SCHEMA_VERSION` in Kotlin.
const int kXrKitSchemaVersion = 11;

/// Spatial mode of the current Activity.
enum XrSpaceMode {
  /// The device has no Android XR spatial support.
  unavailable,

  /// The device supports spatial UI but no XR session is running (Activity
  /// detached, or session creation failed; see
  /// [XrCapabilities.sessionMessage]).
  unknown,

  /// The app shares space with other apps (Home Space).
  home,

  /// The app has the whole environment (Full Space).
  full,
}

/// Immutable snapshot of what the device and current Activity can do.
///
/// Hardware support ([spatialApiSupported]) is separate from the current
/// state ([spaceMode], [activityAttached]) and from what may be requested
/// right now ([canRequestFullSpace], [canRequestHomeSpace]).
@immutable
class XrCapabilities {
  const XrCapabilities({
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

  /// Reported where the Android host is not present (any non-Android platform).
  static const XrCapabilities unavailable = XrCapabilities(
    spatialApiSupported: false,
    spatialApiVersion: 0,
    openXrSupported: false,
    openXrVersion: 0,
    activityAttached: false,
    spaceMode: XrSpaceMode.unavailable,
    canRequestFullSpace: false,
    canRequestHomeSpace: false,
    sdkInt: 0,
    deviceModel: '',
  );

  /// The device declares `android.software.xr.api.spatial`.
  final bool spatialApiSupported;

  /// Version of the spatial feature, or 0 when unsupported.
  final int spatialApiVersion;

  /// The device declares `android.software.xr.api.openxr`.
  final bool openXrSupported;

  /// Version of the OpenXR feature, or 0 when unsupported.
  final int openXrVersion;

  /// An Activity is attached to the Flutter engine.
  final bool activityAttached;

  final XrSpaceMode spaceMode;
  final bool canRequestFullSpace;
  final bool canRequestHomeSpace;

  /// Android `Build.VERSION.SDK_INT`, or 0 off Android.
  final int sdkInt;

  /// Android `Build.MODEL`, or empty off Android.
  final String deviceModel;

  /// Why the XR session is not running on a spatial device, if known.
  final String? sessionMessage;

  /// True on Android XR hardware, whatever the current mode.
  bool get isXrDevice => spatialApiSupported;

  XrCapabilities copyWith({
    bool? spatialApiSupported,
    int? spatialApiVersion,
    bool? openXrSupported,
    int? openXrVersion,
    bool? activityAttached,
    XrSpaceMode? spaceMode,
    bool? canRequestFullSpace,
    bool? canRequestHomeSpace,
    int? sdkInt,
    String? deviceModel,
    String? sessionMessage,
  }) {
    return XrCapabilities(
      spatialApiSupported: spatialApiSupported ?? this.spatialApiSupported,
      spatialApiVersion: spatialApiVersion ?? this.spatialApiVersion,
      openXrSupported: openXrSupported ?? this.openXrSupported,
      openXrVersion: openXrVersion ?? this.openXrVersion,
      activityAttached: activityAttached ?? this.activityAttached,
      spaceMode: spaceMode ?? this.spaceMode,
      canRequestFullSpace: canRequestFullSpace ?? this.canRequestFullSpace,
      canRequestHomeSpace: canRequestHomeSpace ?? this.canRequestHomeSpace,
      sdkInt: sdkInt ?? this.sdkInt,
      deviceModel: deviceModel ?? this.deviceModel,
      sessionMessage: sessionMessage ?? this.sessionMessage,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is XrCapabilities &&
      other.spatialApiSupported == spatialApiSupported &&
      other.spatialApiVersion == spatialApiVersion &&
      other.openXrSupported == openXrSupported &&
      other.openXrVersion == openXrVersion &&
      other.activityAttached == activityAttached &&
      other.spaceMode == spaceMode &&
      other.canRequestFullSpace == canRequestFullSpace &&
      other.canRequestHomeSpace == canRequestHomeSpace &&
      other.sdkInt == sdkInt &&
      other.deviceModel == deviceModel &&
      other.sessionMessage == sessionMessage;

  @override
  int get hashCode => Object.hash(
    spatialApiSupported,
    spatialApiVersion,
    openXrSupported,
    openXrVersion,
    activityAttached,
    spaceMode,
    canRequestFullSpace,
    canRequestHomeSpace,
    sdkInt,
    deviceModel,
    sessionMessage,
  );

  @override
  String toString() =>
      'XrCapabilities(spatial: $spatialApiSupported v$spatialApiVersion, '
      'openXr: $openXrSupported v$openXrVersion, '
      'activityAttached: $activityAttached, mode: ${spaceMode.name}, '
      'canRequestFull: $canRequestFullSpace, canRequestHome: $canRequestHomeSpace, '
      'sdk: $sdkInt, model: $deviceModel'
      '${sessionMessage == null ? '' : ', session: $sessionMessage'})';
}

/// Why an xr_kit request failed.
enum XrErrorCode {
  /// The device or this version of xr_kit cannot do it.
  unsupported,

  /// A required permission was denied.
  permissionDenied,

  /// No Activity is attached to the Flutter engine.
  activityDetached,

  /// The XR session ended or was lost.
  sessionLost,

  /// The sound, anchor, asset or file asked for doesn't exist.
  notFound,

  /// The Dart and native halves of xr_kit disagree on the bridge schema.
  schemaMismatch,

  /// Any other native failure. See [XrException.message].
  unknown,
}

/// Typed failure from xr_kit.
class XrException implements Exception {
  const XrException(this.code, [this.message]);

  final XrErrorCode code;
  final String? message;

  @override
  String toString() => message == null
      ? 'XrException(${code.name})'
      : 'XrException(${code.name}): $message';
}

/// How an experimental secondary panel's Flutter view renders.
enum XrPanelRenderMode {
  /// A `SurfaceView`. Flutter's default on Android.
  surface,

  /// A `TextureView`. Composited with the view tree; can help when a
  /// surface doesn't show inside a spatial panel.
  texture,
}

/// Which edge of the main panel an experimental panel sits against.
///
/// The panel is attached to the main panel, so it follows when the main
/// panel moves. A small panel [below] or [above] works as an orbiter-style
/// toolbar. The user can still move it with its own handle.
enum XrPanelPlacement { right, left, above, below }

/// What an experimental panel is attached to.
enum XrPanelParent {
  /// The main panel: the panel follows when the main panel moves, and its
  /// pose is relative to the main panel.
  mainPanel,

  /// The activity space: the panel stays where it is when the main panel
  /// moves, and its pose is in activity space.
  activitySpace,

  /// An anchor: the panel stays at that place in the room, follows the
  /// anchor as tracking refines it, and its pose is in the anchor's space.
  anchor,
}

/// How the display shows app content against the real world.
enum XrDisplayBlendMode {
  /// See-through glasses such as the XREAL Aura: light is added to the
  /// view of the room, so black is transparent and dark colours look faint.
  /// Use bright colours.
  additive,

  /// An opaque headset: content covers what is behind it, and the room is
  /// shown through cameras (passthrough).
  alphaBlend,

  /// No XR display, e.g. a phone.
  noDisplay,

  /// The device didn't say.
  unknown,
}

/// Smallest and largest side, in pixels, for an experimental panel.
const int kXrPanelMinPx = 64;
const int kXrPanelMaxPx = 4096;

/// How many experimental panels can be open at once, besides the main one.
const int kXrMaxExperimentalPanels = 4;

/// The id [XrKit.openExperimentalPanel] uses when the caller gives none.
const String kXrDefaultPanelId = 'default';

/// Result of [XrKit.openExperimentalPanel].
///
/// Experimental (plan row 06). The API may change or be removed.
class XrExperimentalPanel {
  const XrExperimentalPanel({
    this.id = kXrDefaultPanelId,
    required this.startup,
    required this.widthPx,
    required this.heightPx,
    required this.renderMode,
    this.placement = XrPanelPlacement.right,
    this.parent = XrPanelParent.mainPanel,
    this.anchorId,
  });

  /// The id the panel was opened with.
  final String id;

  /// From the request until the panel's first Flutter frame.
  final Duration startup;
  final int widthPx;
  final int heightPx;
  final XrPanelRenderMode renderMode;
  final XrPanelPlacement placement;

  /// What the panel is attached to, and so the space of its pose.
  final XrPanelParent parent;

  /// The anchor it is attached to, for [XrPanelParent.anchor].
  final String? anchorId;

  @override
  String toString() =>
      'XrExperimentalPanel($id, ${renderMode.name}, ${placement.name}, '
      'in ${parent.name}, '
      '${widthPx}x$heightPx, first frame ${startup.inMilliseconds} ms)';
}
