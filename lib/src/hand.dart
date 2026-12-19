import 'package:flutter/foundation.dart';

import 'pose.dart';

enum XrHandSide { left, right }

/// Hand joints, in the order Jetpack XR reports them.
enum XrHandJoint {
  palm,
  wrist,
  thumbMetacarpal,
  thumbProximal,
  thumbDistal,
  thumbTip,
  indexMetacarpal,
  indexProximal,
  indexIntermediate,
  indexDistal,
  indexTip,
  middleMetacarpal,
  middleProximal,
  middleIntermediate,
  middleDistal,
  middleTip,
  ringMetacarpal,
  ringProximal,
  ringIntermediate,
  ringDistal,
  ringTip,
  littleMetacarpal,
  littleProximal,
  littleIntermediate,
  littleDistal,
  littleTip,
}

/// One hand from [XrKit.hand]: its tracking state and, while tracked, the
/// pose of every joint in perception space.
@immutable
class XrHand {
  const XrHand({
    required this.side,
    required this.trackingState,
    this.joints = const {},
  });

  /// Default distance between thumb and index tips, in meters, below which
  /// [isPinching] reports a pinch.
  static const double defaultPinchThreshold = 0.025;

  final XrHandSide side;
  final XrTrackingState trackingState;

  /// Every joint while tracked; empty otherwise.
  final Map<XrHandJoint, XrPose> joints;

  bool get isTracked =>
      trackingState == XrTrackingState.tracking && joints.isNotEmpty;

  /// Meters between the thumb tip and index fingertip, or null when the
  /// hand isn't tracked.
  double? get pinchDistance {
    final thumb = joints[XrHandJoint.thumbTip];
    final index = joints[XrHandJoint.indexTip];
    if (!isTracked || thumb == null || index == null) return null;
    return thumb.position.distanceTo(index.position);
  }

  /// True while the thumb and index tips are within [threshold] meters.
  bool isPinching({double threshold = defaultPinchThreshold}) {
    final d = pinchDistance;
    return d != null && d < threshold;
  }

  @override
  String toString() =>
      'XrHand(${side.name}, ${trackingState.name}, ${joints.length} joints'
      '${pinchDistance == null ? '' : ', pinch ${(pinchDistance! * 100).toStringAsFixed(1)} cm'})';
}
