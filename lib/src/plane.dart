import 'package:flutter/foundation.dart';

import 'pose.dart';

/// Which way a detected surface faces.
enum XrPlaneType {
  /// Floors, tables: faces up.
  horizontalUp,

  /// Ceilings: faces down.
  horizontalDown,

  /// Walls.
  vertical,
}

/// What the system thinks a surface is, when it can tell.
enum XrPlaneLabel { unknown, wall, floor, ceiling, table }

/// Where a ray from `XrKit.hitTest` met a real surface.
@immutable
class XrHit {
  const XrHit({required this.pose, required this.distance, this.planeId});

  /// The point on the surface, in perception space. Its +y is the surface
  /// normal, so it works as an anchor pose for something resting there.
  final XrPose pose;

  /// Meters from the ray's origin.
  final double distance;

  /// The [XrPlane.id] of the surface hit, when it was a detected plane.
  final String? planeId;

  @override
  bool operator ==(Object other) =>
      other is XrHit &&
      other.pose == pose &&
      other.distance == distance &&
      other.planeId == planeId;

  @override
  int get hashCode => Object.hash(pose, distance, planeId);

  @override
  String toString() =>
      'XrHit(${distance.toStringAsFixed(2)} m at ${pose.position}'
      '${planeId == null ? '' : ', plane $planeId'})';
}

/// A flat surface the device has detected, from `XrKit.planes`.
///
/// Surfaces grow and move as the device sees more of the room; poll for
/// updates. The same surface keeps its [id] across polls.
@immutable
class XrPlane {
  const XrPlane({
    required this.id,
    required this.type,
    required this.label,
    required this.centerPose,
    required this.width,
    required this.depth,
    this.polygon = const [],
    required this.trackingState,
  });

  final String id;
  final XrPlaneType type;
  final XrPlaneLabel label;

  /// The surface's center in perception space. Its +y is the surface
  /// normal, so `centerPose.compose(XrPose(XrVector3(0, h, 0)))` is `h`
  /// meters above (or in front of) the surface.
  final XrPose centerPose;

  /// Size in meters along [centerPose]'s x axis.
  final double width;

  /// Size in meters along [centerPose]'s z axis.
  final double depth;

  /// The outline, in [centerPose]'s frame (y is always 0). Empty when the
  /// system reports only the extents.
  final List<XrVector3> polygon;

  final XrTrackingState trackingState;

  /// Area of the bounding rectangle, in square meters.
  double get area => width * depth;

  @override
  bool operator ==(Object other) =>
      other is XrPlane &&
      other.id == id &&
      other.type == type &&
      other.label == label &&
      other.centerPose == centerPose &&
      other.width == width &&
      other.depth == depth &&
      listEquals(other.polygon, polygon) &&
      other.trackingState == trackingState;

  @override
  int get hashCode => Object.hash(
    id,
    type,
    label,
    centerPose,
    width,
    depth,
    Object.hashAll(polygon),
    trackingState,
  );

  @override
  String toString() =>
      'XrPlane($id, ${label.name} ${type.name}, '
      '${width.toStringAsFixed(2)} x ${depth.toStringAsFixed(2)} m '
      'at ${centerPose.position}, ${trackingState.name})';
}
