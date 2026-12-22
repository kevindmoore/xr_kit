import 'package:flutter/foundation.dart';

import 'pose.dart';

/// A QR code the device can see, from `XrKit.qrCodes`.
@immutable
class XrQrCode {
  const XrQrCode({
    required this.id,
    required this.data,
    required this.centerPose,
    required this.width,
    required this.height,
    required this.trackingState,
  });

  /// Stays the same while the code is tracked.
  final String id;

  /// The decoded text, such as a URL.
  final String data;

  /// The code's center in perception space. Its +y points out of the code,
  /// so `centerPose.compose(XrPose(XrVector3(0, h, 0)))` is `h` meters in
  /// front of it.
  final XrPose centerPose;

  /// Size in meters along [centerPose]'s x axis.
  final double width;

  /// Size in meters along [centerPose]'s z axis.
  final double height;

  final XrTrackingState trackingState;

  @override
  bool operator ==(Object other) =>
      other is XrQrCode &&
      other.id == id &&
      other.data == data &&
      other.centerPose == centerPose &&
      other.width == width &&
      other.height == height &&
      other.trackingState == trackingState;

  @override
  int get hashCode =>
      Object.hash(id, data, centerPose, width, height, trackingState);

  @override
  String toString() =>
      'XrQrCode($id, "$data", ${width.toStringAsFixed(2)} m at '
      '${centerPose.position}, ${trackingState.name})';
}
