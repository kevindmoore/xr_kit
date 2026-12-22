import 'package:flutter_test/flutter_test.dart';
import 'package:xr_kit/testing/fake_xr_kit_platform.dart';
import 'package:xr_kit/xr_kit.dart';
import 'package:xr_kit_example/draw_order.dart';

void main() {
  late FakeXrKitPlatform fake;
  late XrKit xr;
  late DrawOrderTest drawOrder;

  setUp(() async {
    fake = FakeXrKitPlatform.headset()
      ..grantedPermissions.addAll(XrPermission.values);
    await fake.requestFullSpace();
    xr = XrKit(platform: fake);
    drawOrder = DrawOrderTest(xr);
  });

  tearDown(() {
    drawOrder.dispose();
    xr.dispose();
  });

  test('opens both panels on one anchor, in front of the main panel', () async {
    await drawOrder.open(XrPanelRenderMode.texture);
    expect(drawOrder.isOpen, isTrue, reason: drawOrder.status);
    final far = fake.experimentalPanels[DrawOrderTest.farId]!;
    final near = fake.experimentalPanels[DrawOrderTest.nearId]!;
    for (final p in [far, near]) {
      expect(p.parent, XrPanelParent.anchor);
      expect(p.renderMode, XrPanelRenderMode.texture);
    }
    expect(near.anchorId, far.anchorId);
    expect(
      DrawOrderTest.nearPose.position.z,
      greaterThan(DrawOrderTest.farPose.position.z),
    );
  });

  test('reopening replaces the run, close removes both', () async {
    await drawOrder.open(XrPanelRenderMode.surface);
    await drawOrder.open(XrPanelRenderMode.texture);
    expect(fake.anchors, hasLength(1));
    await drawOrder.setDepthTest(true);
    expect(drawOrder.status, 'Depth test on (texture)');
    await drawOrder.close();
    expect(drawOrder.isOpen, isFalse);
    expect(fake.experimentalPanels, isEmpty);
    expect(fake.anchors, isEmpty);
  });
}
