import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Runtime permissions xr_kit can request with [XrKit.requestPermission].
/// The app must also declare each one in its `AndroidManifest.xml`.
enum XrPermission {
  /// `android.permission.HEAD_TRACKING`, for [XrKit.headPose].
  headTracking,

  /// `android.permission.SCENE_UNDERSTANDING_COARSE`, for anchors.
  sceneUnderstanding,

  /// `android.permission.HAND_TRACKING`, for [XrKit.hand].
  handTracking,
}

/// Whether a pose is currently being tracked.
enum XrTrackingState {
  /// The pose is current.
  tracking,

  /// Tracking is temporarily lost; the pose is the last known one.
  paused,

  /// Tracking has stopped and will not resume.
  stopped,
}

/// A point or direction in meters.
@immutable
class XrVector3 {
  const XrVector3(this.x, this.y, this.z);

  static const XrVector3 zero = XrVector3(0, 0, 0);

  final double x;
  final double y;
  final double z;

  XrVector3 operator +(XrVector3 o) => XrVector3(x + o.x, y + o.y, z + o.z);

  XrVector3 operator -(XrVector3 o) => XrVector3(x - o.x, y - o.y, z - o.z);

  XrVector3 operator *(double s) => XrVector3(x * s, y * s, z * s);

  double get length => math.sqrt(x * x + y * y + z * z);

  /// Straight-line distance to [o].
  double distanceTo(XrVector3 o) => (this - o).length;

  @override
  bool operator ==(Object other) =>
      other is XrVector3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() =>
      '(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, '
      '${z.toStringAsFixed(3)})';
}

/// A rotation as a unit quaternion.
@immutable
class XrQuaternion {
  const XrQuaternion(this.x, this.y, this.z, this.w);

  static const XrQuaternion identity = XrQuaternion(0, 0, 0, 1);

  /// Rotation of [radians] about the unit vector [axis].
  factory XrQuaternion.axisAngle(XrVector3 axis, double radians) {
    final s = math.sin(radians / 2);
    return XrQuaternion(
      axis.x * s,
      axis.y * s,
      axis.z * s,
      math.cos(radians / 2),
    );
  }

  final double x;
  final double y;
  final double z;
  final double w;

  /// Hamilton product: `a * b` applies `b` first, then `a`.
  XrQuaternion operator *(XrQuaternion o) => XrQuaternion(
    w * o.x + x * o.w + y * o.z - z * o.y,
    w * o.y - x * o.z + y * o.w + z * o.x,
    w * o.z + x * o.y - y * o.x + z * o.w,
    w * o.w - x * o.x - y * o.y - z * o.z,
  );

  XrQuaternion get conjugate => XrQuaternion(-x, -y, -z, w);

  /// [v] rotated by this quaternion.
  XrVector3 rotate(XrVector3 v) {
    // v' = v + 2w(q x v) + 2 q x (q x v), with q the vector part.
    final tx = 2 * (y * v.z - z * v.y);
    final ty = 2 * (z * v.x - x * v.z);
    final tz = 2 * (x * v.y - y * v.x);
    return XrVector3(
      v.x + w * tx + (y * tz - z * ty),
      v.y + w * ty + (z * tx - x * tz),
      v.z + w * tz + (x * ty - y * tx),
    );
  }

  /// Heading about the vertical (+y) axis in degrees, 0 when facing -z and
  /// positive when turned left.
  double get yawDegrees {
    final f = rotate(const XrVector3(0, 0, -1));
    // Adding 0.0 turns -0.0 into 0.0, so an untouched heading prints "0.0".
    return math.atan2(-f.x, -f.z) * 180 / math.pi + 0.0;
  }

  @override
  bool operator ==(Object other) =>
      other is XrQuaternion &&
      other.x == x &&
      other.y == y &&
      other.z == z &&
      other.w == w;

  @override
  int get hashCode => Object.hash(x, y, z, w);

  @override
  String toString() =>
      'XrQuaternion(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, '
      '${z.toStringAsFixed(3)}, ${w.toStringAsFixed(3)})';
}

/// A position and orientation in the session's perception (world) space:
/// meters, +x right, +y up, -z forward, with the origin wherever tracking
/// started. Use [compose] to place things relative to another pose, for
/// example a point one meter in front of the head:
///
/// ```dart
/// final ahead = head.pose.compose(const XrPose(XrVector3(0, 0, -1)));
/// ```
@immutable
class XrPose {
  const XrPose([
    this.position = XrVector3.zero,
    this.orientation = XrQuaternion.identity,
  ]);

  static const XrPose identity = XrPose();

  final XrVector3 position;
  final XrQuaternion orientation;

  /// [local], given relative to this pose, expressed in this pose's space.
  XrPose compose(XrPose local) => XrPose(
    position + orientation.rotate(local.position),
    orientation * local.orientation,
  );

  /// [point], given relative to this pose, in this pose's space.
  XrVector3 transformPoint(XrVector3 point) =>
      position + orientation.rotate(point);

  /// The pose that undoes this one, so `p.inverse.compose(p)` is identity.
  XrPose get inverse {
    final q = orientation.conjugate;
    return XrPose(q.rotate(position * -1), q);
  }

  /// Unit vector this pose faces (its local -z).
  XrVector3 get forward => orientation.rotate(const XrVector3(0, 0, -1));

  @override
  bool operator ==(Object other) =>
      other is XrPose &&
      other.position == position &&
      other.orientation == orientation;

  @override
  int get hashCode => Object.hash(position, orientation);

  @override
  String toString() => 'XrPose($position, $orientation)';
}

/// A pose with its tracking state.
@immutable
class XrTrackedPose {
  const XrTrackedPose(this.pose, this.trackingState);

  final XrPose pose;
  final XrTrackingState trackingState;

  @override
  String toString() => 'XrTrackedPose(${trackingState.name}, $pose)';
}

/// A fixed point in the world that the device keeps track of as its
/// understanding of the room improves. Read its latest pose with
/// [XrKit.anchor]; release it with [XrKit.detachAnchor].
@immutable
class XrAnchor {
  const XrAnchor({
    required this.id,
    required this.pose,
    required this.trackingState,
    this.persistentId,
  });

  /// Valid for this XR session only.
  final String id;
  final XrPose pose;
  final XrTrackingState trackingState;

  /// The id it is saved under on the device, when it was created with
  /// `persist: true` or restored. Store it and pass it to
  /// `XrKit.restoreAnchor` after the app restarts.
  final String? persistentId;

  @override
  String toString() =>
      'XrAnchor($id, ${trackingState.name}, $pose'
      '${persistentId == null ? '' : ', saved as $persistentId'})';
}
