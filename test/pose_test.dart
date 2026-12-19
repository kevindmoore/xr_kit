import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xr_kit/xr_kit.dart';

Matcher _near(XrVector3 v) => isA<XrVector3>()
    .having((e) => e.x, 'x', closeTo(v.x, 1e-9))
    .having((e) => e.y, 'y', closeTo(v.y, 1e-9))
    .having((e) => e.z, 'z', closeTo(v.z, 1e-9));

void main() {
  const up = XrVector3(0, 1, 0);
  final left90 = XrQuaternion.axisAngle(up, math.pi / 2);

  test('identity leaves points alone', () {
    expect(
      XrPose.identity.transformPoint(const XrVector3(1, 2, 3)),
      const XrVector3(1, 2, 3),
    );
    expect(XrPose.identity.forward, const XrVector3(0, 0, -1));
  });

  test('turning left 90 degrees faces -x', () {
    expect(
      left90.rotate(const XrVector3(0, 0, -1)),
      _near(const XrVector3(-1, 0, 0)),
    );
    expect(left90.yawDegrees, closeTo(90, 1e-9));
    expect(XrQuaternion.identity.yawDegrees, closeTo(0, 1e-9));
    expect(XrQuaternion.identity.yawDegrees.toStringAsFixed(1), '0.0');
  });

  test('a point one meter ahead of a turned head', () {
    final head = XrPose(const XrVector3(0, 1.6, 0), left90);
    final ahead = head.compose(const XrPose(XrVector3(0, 0, -1)));
    expect(ahead.position, _near(const XrVector3(-1, 1.6, 0)));
    expect(ahead.orientation.yawDegrees, closeTo(90, 1e-9));
  });

  test('inverse undoes a pose', () {
    final p = XrPose(const XrVector3(1, -2, 3), left90 * left90);
    final back = p.inverse.compose(p);
    expect(back.position, _near(XrVector3.zero));
    expect(back.orientation.w.abs(), closeTo(1, 1e-9));
  });

  test('quaternion product applies the right-hand rotation first', () {
    final down = XrQuaternion.axisAngle(const XrVector3(1, 0, 0), -math.pi / 2);
    // Pitch down first, then turn left: forward ends up pointing down.
    expect(
      (left90 * down).rotate(const XrVector3(0, 0, -1)),
      _near(const XrVector3(0, -1, 0)),
    );
    // Turn left first, then pitch down about world x: forward stays -x.
    expect(
      (down * left90).rotate(const XrVector3(0, 0, -1)),
      _near(const XrVector3(-1, 0, 0)),
    );
  });

  test('distance between points', () {
    expect(const XrVector3(0, 0, 0).distanceTo(const XrVector3(3, 4, 0)), 5);
  });
}
