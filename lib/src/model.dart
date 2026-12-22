import 'package:flutter/foundation.dart';

import 'pose.dart';

/// A glTF model loaded with `XrKit.loadModel`, ready to place.
///
/// Valid until it is unloaded or the XR session ends; after that, load it
/// again.
class XrModel {
  const XrModel(this.id, this.source);

  /// Host-side model id.
  final int id;

  /// The asset key or file path it was loaded from, for diagnostics.
  final String source;

  @override
  bool operator ==(Object other) =>
      other is XrModel && other.id == id && other.source == source;

  @override
  int get hashCode => Object.hash(id, source);

  @override
  String toString() => 'XrModel($id, $source)';
}

/// What the user did to an interactive model.
enum XrModelEventKind {
  /// Pointed at it (or pinched it) and let go without dragging.
  tap,

  /// Grabbed it to move it.
  moveStart,

  /// Let go after moving it; [XrModelEvent.pose] is where it ended up.
  moveEnd,
}

/// The user tapped or moved a model made interactive with
/// `XrKit.setModelInteraction`, from `XrKit.modelEvents`.
@immutable
class XrModelEvent {
  const XrModelEvent({
    required this.instanceId,
    required this.kind,
    required this.pose,
  });

  /// The [XrModelInstance.id] of the model.
  final String instanceId;
  final XrModelEventKind kind;

  /// The model's pose now, in the space it was placed in (relative to its
  /// anchor, or perception space), so it can go straight to
  /// `XrKit.moveModel`.
  final XrPose pose;

  @override
  bool operator ==(Object other) =>
      other is XrModelEvent &&
      other.instanceId == instanceId &&
      other.kind == kind &&
      other.pose == pose;

  @override
  int get hashCode => Object.hash(instanceId, kind, pose);

  @override
  String toString() => 'XrModelEvent($instanceId, ${kind.name}, $pose)';
}

/// One placed copy of an [XrModel], returned by `XrKit.placeModel`.
class XrModelInstance {
  const XrModelInstance({
    required this.id,
    required this.model,
    required this.size,
    this.anchorId,
  });

  /// Host-side instance id, for `XrKit.moveModel` and `XrKit.removeModel`.
  final String id;

  /// The model it is a copy of.
  final XrModel model;

  /// The model's bounding box (width, height, depth) in meters, before
  /// scaling. Zero when the system couldn't report it.
  final XrVector3 size;

  /// The anchor it is placed relative to, or null for a world pose.
  final String? anchorId;

  @override
  bool operator ==(Object other) =>
      other is XrModelInstance &&
      other.id == id &&
      other.model == model &&
      other.size == size &&
      other.anchorId == anchorId;

  @override
  int get hashCode => Object.hash(id, model, size, anchorId);

  @override
  String toString() =>
      'XrModelInstance($id, ${model.source}, at ${anchorId ?? 'world pose'})';
}
